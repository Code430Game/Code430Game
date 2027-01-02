"""CLI: python -m osm_import --bbox S,W,N,E --out DIR [--osm-json FILE] [--config FILE]

Subcommand `crop` cuts a fixture out of a cached extract:
python -m osm_import crop --osm-json FILE --bbox S,W,N,E --out FILE
"""

from __future__ import annotations

import argparse
import json
import logging
import shutil
import subprocess
import sys
from collections import Counter
from pathlib import Path

from osm_import.barriers import build_barriers
from osm_import.bridges import bridges_query, build_bridges
from osm_import.buildings import build_buildings, buildings_query
from osm_import.circuits import (
    RACEWAY,
    build_facilities,
    facilities_query,
    has_raceway,
    showroom_lots,
    stalls_estimate,
)
from osm_import.elevation import DEM_SOURCES, FlatSource, SyntheticSource, hrdem_source
from osm_import.entrances import build_entrances, entrances_query, mapped_doors
from osm_import.export import dump_json, edges_to_list, pedestrian_to_list
from osm_import.facades import build_facades
from osm_import.fetch import DEFAULT_CACHE_DIR, fetch_bbox, fetch_query
from osm_import.garages import build_garages
from osm_import.houses import build_house_hints
from osm_import.osm_data import BBox, OsmData
from osm_import.pack import (
    EMPTY_OVERRIDES,
    ChunkSampler,
    build_terrain,
    clamp_under_decks,
    cut_under_deep_paths,
    elevation_attribution_for,
    lift_buried_paths,
    restore_road_beds,
    write_pack,
)
from osm_import.parking import build_parking, parking_query
from osm_import.pipeline import load_cfg, run_pipeline, write_outputs
from osm_import.projection import Projector
from osm_import.region import (
    RegionError,
    border_of,
    check_origin,
    check_siblings,
    look_past_border,
    projector_for,
)
from osm_import.ribbons import clear_road_surfaces
from osm_import.services import build_services, services_query
from osm_import.storefronts import build_storefronts, storefronts_query
from osm_import.transitions import compare as compare_transitions
from osm_import.validation import render_markdown
from osm_import.vegetation import build_vegetation, vegetation_query
from osm_import.walls import build_walls, shape_ground_at_walls
from osm_import.water import build_water, water_query
from osm_import.yards import build_yards
from pack_tools.validate import ADS_NAME, GENERATED, OVERRIDES_SCHEMA_PATH, REPO_ROOT, load_schema

VEHICLES_PATH = REPO_ROOT / "game" / "actors" / "vehicles" / "vehicles.v0.json"


def _previous_pack(args: argparse.Namespace) -> tuple[Path | None, dict]:
    """Use the selected pack or find a previous manifest with the same ID."""
    if args.no_previous:
        return None, {}
    packs = REPO_ROOT / "packs"
    candidates = (
        [args.previous]
        if args.previous is not None
        else [
            packs / args.pack_out.name,
            packs / args.pack_id.rsplit(".", 1)[-1],
            args.pack_out,
            *(path.parent for path in sorted(packs.glob("*/pack.json"))),
        ]
    )
    for folder in dict.fromkeys(candidates):
        path = folder / "pack.json"
        if path.is_file():
            manifest = json.loads(path.read_text(encoding="utf-8"))
            if args.previous is not None or manifest.get("id") == args.pack_id:
                return folder, manifest
    if args.previous is not None:
        parser_error(f"{args.previous / 'pack.json'}: previous pack manifest is missing")
    return None, {}


def _pack_file(folder: Path, rel: Path) -> Path:
    """Resolve a pack file without following paths outside its folder."""
    target = (folder / rel).resolve()
    if (
        rel.is_absolute()
        or ".." in rel.parts
        or any(p.startswith(".") for p in rel.parts)
        or not target.is_relative_to(folder.resolve())
        or any(p.startswith(".") for p in target.relative_to(folder.resolve()).parts)
    ):
        parser_error(f"{rel}: invalid pack file path in {folder}")
    return target


def _copy_extra(source: Path, target: Path) -> None:
    """Copy a pack extra and report the destination."""
    if source.resolve() != target.resolve() and not (target.exists() and source.samefile(target)):
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)
        print(f"carried over {target}")


def _previous_transitions(previous: Path) -> dict | None:
    """What the previous pack's report says is left of lane steps and shared ground."""
    report = previous / "validation_report.json"
    if not report.is_file():
        return None
    return json.loads(report.read_text(encoding="utf-8")).get("transitions")


def _stale_track_files(previous: Path) -> set[str]:
    """The previous pack's files that came from its race track, to go if the new export has none:
    the showroom always, the laps when its roads include a raceway (else they are authored)."""
    names = {"showroom.v0.json"}
    graph = previous / "road_graph.v0.json"
    if graph.is_file():
        try:
            edges = json.loads(graph.read_text(encoding="utf-8")).get("edges", [])
        except json.JSONDecodeError:
            edges = []  # an unreadable old graph: keep the laps rather than lose authored ones
        if any(e.get("class") == RACEWAY for e in edges):
            names.add("lap.v0.json")
    return names


def _carry_extras(
    previous: Path, out: Path, paths: dict[str, Path], required: set[Path], stale: set[str]
) -> None:
    """Copy authored files while skipping generated layers, `stale` ones and mesh caches."""
    generated = {p.relative_to(out) for p in paths.values()} | {Path(name) for name in stale}
    generated.update(
        Path(name)
        for name, _, _ in GENERATED
        if name not in {"lap.v0.json", "turf.v0.json", "pickups.v0.json"}
        and Path(name) not in required
    )
    for source in sorted(previous.rglob("*")):
        rel = source.relative_to(previous)
        if rel in generated or rel.parts[0] in {"terrain", "chunks"}:
            continue
        if any(part.startswith(".") for part in rel.parts) or not source.is_file():
            continue
        _copy_extra(_pack_file(previous, rel), _pack_file(out, rel))


def _source(layer: str, meta: dict | None, path: Path | None = None) -> dict:
    """Where one layer's data came from, for the road graph's meta (AGENTS.md: record the
    source URL and timestamp in the generated output). Every query is its own snapshot."""
    if path is not None:
        return {"kind": "file", "layer": layer, "path": path.name}
    return dict(sorted({**(meta or {}), "layer": layer}.items()))


def importer_commit() -> str:
    """The game commit this importer runs from, with `-dirty` when tools/osm_import has
    uncommitted changes; "unknown" outside a git checkout."""
    here = Path(__file__).resolve().parent
    try:
        head = subprocess.run(
            ["git", "rev-parse", "--short=12", "HEAD"],
            cwd=here,
            capture_output=True,
            text=True,
            check=True,
        ).stdout.strip()
        dirty = subprocess.run(
            ["git", "status", "--porcelain", "--", "."],
            cwd=here,
            capture_output=True,
            text=True,
            check=True,
        ).stdout.strip()
    except (OSError, subprocess.CalledProcessError):
        return "unknown"
    return head + ("-dirty" if dirty else "")


def build_stamp(sources: list[dict], commit: str) -> dict:
    """pack.json `build`: the importer commit and, per input layer, the OSM snapshot time
    (or the file name for a layer read from disk), so a diff shows whether data or code moved."""
    inputs = {}
    for s in sources:
        layer = str(s.get("layer", ""))
        if layer:
            inputs[layer] = s.get("osm_base_timestamp") or s.get("path")
    return {"importer": commit, "inputs": dict(sorted(inputs.items()))}


def _import(args: argparse.Namespace) -> int:
    region = None
    if args.region is not None:
        region = json.loads(args.region.read_text(encoding="utf-8"))
        if region.get("bbox") is not None:
            s, w, n, e = region["bbox"]
            args.bbox = f"{s},{w},{n},{e}"
        args.pack_id = region.get("pack_id", args.pack_id)
        args.pack_name = args.pack_name or region.get("pack_name") or region.get("name")
        args.title = args.title or region.get("pack_name") or region.get("name")
        args.dem = args.dem or region.get("dem")
        # A region may name every layer's input file (a generated district, or a cached
        # extract), so the import runs with no network at all. Paths are relative to the file.
        base = args.region.parent
        for layer, attr in (
            ("osm", "osm_json"),
            ("water", "water_json"),
            ("buildings", "buildings_json"),
            ("parking", "parking_json"),
            ("bridges", "bridges_json"),
            ("services", "services_json"),
            ("storefronts", "storefronts_json"),
            ("entrances", "entrances_json"),
            ("vegetation", "vegetation_json"),
            ("facilities", "facilities_json"),
        ):
            rel = region.get("inputs", {}).get(layer)
            if rel and getattr(args, attr) is None:
                setattr(args, attr, base / rel)
        args.extras = [base / rel for rel in region.get("extras", [])]
        args.spawn = region.get("spawn")
        args.synthetic = region.get("synthetic")
        # A region that isn't OpenStreetMap data names its own licence and credit.
        args.license = {k: region[k] for k in ("license", "attribution") if k in region} or None
        if args.license and region.get("description"):
            args.license["description"] = region["description"]
    try:
        if region is not None:
            check_siblings(args.region, region)
            proj, bbox = projector_for(region, BBox.parse(args.bbox) if args.bbox else None)
        else:
            bbox = BBox.parse(args.bbox)
            proj = Projector.for_bbox(bbox)
        if args.pack_out:
            check_origin(args.pack_out, proj.frame, args.new_origin)
    except RegionError as exc:
        parser_error(str(exc))
    border = border_of(region) if region is not None else None
    previous, previous_manifest = _previous_pack(args) if args.pack_out else (None, {})
    if previous is not None and previous_manifest.get("map"):
        # Carried files are placed relative to the previous pack's origin: an export into a new
        # folder must keep it too, unless --new-origin says the move is intended.
        try:
            check_origin(previous, proj.frame, args.new_origin)
        except RegionError as exc:
            parser_error(f"previous pack {previous}: {exc}")
    args.dem = args.dem or "hrdem"
    stale = _stale_track_files(previous) if previous is not None else set()
    # Read now: an export into the previous pack's own folder writes over it.
    transitions_before = _previous_transitions(previous) if previous is not None else None
    cfg, cfg_name = load_cfg(args.config)
    if args.osm_json:
        data = OsmData.load(args.osm_json)
    else:
        data = fetch_bbox(look_past_border(bbox, region), cache_dir=args.cache_dir)
    if args.dem in DEM_SOURCES:
        look = look_past_border(bbox, region)
        elevation = hrdem_source(look, proj, args.cache_dir, kind=args.dem)
    elif args.dem == "synthetic":
        elevation = SyntheticSource(**(getattr(args, "synthetic", None) or {}))
    elif args.dem == "flat":
        elevation = FlatSource()
    else:
        elevation = None
    # Motorsport facilities name the raceways inside them (add-race-tracks): looked up only when
    # the map has a raceway, and never over the network for a region with its own map inputs.
    f_payload, f_source = {}, None
    if has_raceway(data):
        if args.facilities_json:
            f_payload = json.loads(args.facilities_json.read_text(encoding="utf-8"))
            f_source = _source("facilities", None, args.facilities_json)
        elif not args.osm_json:
            f_payload, meta = fetch_query(facilities_query(bbox), bbox, args.cache_dir)
            f_source = _source("facilities", meta)
    result = run_pipeline(
        data,
        bbox,
        cfg,
        cfg_name,
        elevation,
        proj,
        border_chunks=border,
        finalize_sidewalk_joins=args.pack_out is None,
        facilities=build_facilities(f_payload, proj),
    )
    title = args.title or bbox.overpass()
    if args.pack_out:
        if elevation is None:
            parser_error("--pack-out needs an elevation source (use --dem flat for a test pack)")
        sources = result.graph_dict["meta"]["sources"]
        sources[:] = [_source("roads", src) for src in sources]
        if f_source:
            sources.append(f_source)
        water = None
        if args.water:
            if args.water_json:
                water_payload = json.loads(args.water_json.read_text(encoding="utf-8"))
                sources.append(_source("water", None, args.water_json))
            else:
                water_payload, meta = fetch_query(water_query(bbox), bbox, args.cache_dir)
                sources.append(_source("water", meta))
            water = build_water(water_payload, bbox, proj, elevation)
            result.report.summary["water"] = {
                "polygons": len(water.polygons),
                "skipped": water.skipped,
            }
        buildings = None
        if args.buildings:
            if args.buildings_json:
                b_payload = json.loads(args.buildings_json.read_text(encoding="utf-8"))
                sources.append(_source("buildings", None, args.buildings_json))
            else:
                b_payload, meta = fetch_query(buildings_query(bbox), bbox, args.cache_dir)
                sources.append(_source("buildings", meta))
            buildings = build_buildings(b_payload, bbox, proj, elevation, cfg.buildings)
            houses = build_house_hints(buildings, result.graph)
            result.report.summary["buildings"] = {
                "footprints": len(buildings.buildings),
                "skipped": buildings.skipped[:20],
                "height_sources": buildings.height_sources,
                "house_types": dict(sorted(Counter(h.type for h in houses.values()).items())),
            }
        chunks, tstats = build_terrain(
            result.graph, elevation, proj.bbox_local(bbox), water, cfg.water_depth_m, buildings, cfg
        )
        # Bridges after the terrain (pier feet stand on it); they lift deck walkways, so the
        # pedestrian ways are re-exported after them.
        if args.bridges_json:
            outlines = json.loads(args.bridges_json.read_text(encoding="utf-8"))
            sources.append(_source("bridges", None, args.bridges_json))
        else:
            outlines, meta = fetch_query(bridges_query(bbox), bbox, args.cache_dir)
            sources.append(_source("bridges", meta))
        bridges = build_bridges(
            result.graph, ChunkSampler(chunks).sample, cfg.bridges, outlines, proj, water
        )
        tstats["cells_lowered_under_decks"] = clamp_under_decks(chunks, bridges)
        # Lowering under the decks must not leave a ground road above its own bed (a street
        # passing under a viaduct, a ramp beside a deck): put the beds back, then lift any path
        # a little under the ground onto it, and cut the ground along any path deep under it.
        tstats["cells_restored_under_roads"] = restore_road_beds(chunks, result.graph)
        tstats["path_points_lifted"] += lift_buried_paths(result.graph, ChunkSampler(chunks).sample)
        tstats["cells_cut_under_paths"] += cut_under_deep_paths(
            chunks, result.graph, ChunkSampler(chunks).sample
        )
        # The road beds follow centrelines; the drawn surface is wider and bends, so check it too.
        tstats["cells_lowered_under_road_surfaces"] = clear_road_surfaces(chunks, result.graph)
        # Retaining walls where the finished terrain rises steeply beside a road (add-retaining-
        # walls): the ground in front of each is held at the road's or sidewalk's level and
        # the ground behind raised to its top, so the step up to the bank is the wall's face.
        walls = build_walls(result.graph, ChunkSampler(chunks).sample, bridges, cfg)
        tstats["cells_held_before_walls"], tstats["cells_raised_behind_walls"] = (
            shape_ground_at_walls(chunks, result.graph, walls, buildings)
        )
        result.report.summary["retaining_walls"] = walls.counts()
        bridges.reset_pier_feet(ChunkSampler(chunks).sample)
        result.report.summary["bridges"] = bridges.counts()
        # The terrain stage sets pedestrian heights and cuts paths under bridges: re-export them.
        result.graph_dict["pedestrian_ways"] = pedestrian_to_list(result.graph)
        result.graph_dict["edges"] = edges_to_list(result.graph)  # road tunnels (add-road-tunnels)
        # Barriers use final pedestrian heights (curbs), so they come after the terrain.
        # With a border, roads end on its lines: those ends get the roadblocks, tagged by side.
        barriers = build_barriers(
            result.graph,
            elevation,
            buildings,
            cfg,
            result.border.rect if result.border else proj.bbox_local(bbox),
            bridges.infill(),
            border=result.border is not None,
        )
        result.report.summary["barriers"] = barriers.counts
        parking = None
        if args.parking:
            if args.parking_json:
                p_payload = json.loads(args.parking_json.read_text(encoding="utf-8"))
                sources.append(_source("parking", None, args.parking_json))
            else:
                p_payload, meta = fetch_query(parking_query(bbox), bbox, args.cache_dir)
                sources.append(_source("parking", meta))
            # After the terrain: lots take their ground height from the built (graded) terrain.
            parking = build_parking(p_payload, bbox, proj, result.graph, ChunkSampler(chunks), data)
            parking.garages = build_garages(
                data,
                result.graph,
                proj,
                buildings,
                [lot for lot in parking.lots if lot.kind == "underground"],
                ChunkSampler(chunks),
                cfg.parking.get("garages"),
            )
            result.report.summary["parking"] = parking.counts()
        showroom = showroom_lots(result.circuits, parking.lots if parking else [])
        if showroom:
            shown = [lot for lot in parking.lots if lot.id in showroom]
            result.report.summary["showroom"] = {
                "lots": len(showroom),
                "stalls_estimate": stalls_estimate(shown),
                "base_vehicles": len(json.loads(VEHICLES_PATH.read_text("utf-8"))["vehicles"]),
            }
        # Yards after parking: lots, like roads and other buildings, are not yard.
        yards = None
        if buildings is not None:
            yards = build_yards(buildings, result.graph, parking, water)
            result.report.summary["yards"] = yards.counts()
        # Vegetation last: it keeps off the final roads, sidewalks, buildings and water, and
        # stands on the finished terrain.
        if args.vegetation_json:
            v_payload = json.loads(args.vegetation_json.read_text(encoding="utf-8"))
            sources.append(_source("vegetation", None, args.vegetation_json))
        else:
            v_payload, meta = fetch_query(vegetation_query(bbox), bbox, args.cache_dir)
            sources.append(_source("vegetation", meta))
        vegetation = build_vegetation(
            v_payload,
            bbox,
            proj,
            result.graph,
            buildings,
            water,
            ChunkSampler(chunks),
            lots=parking.lots if parking else None,
        )
        result.report.summary["vegetation"] = vegetation.counts()
        if args.services_json:
            s_payload = json.loads(args.services_json.read_text(encoding="utf-8"))
            sources.append(_source("services", None, args.services_json))
        else:
            s_payload, meta = fetch_query(services_query(bbox), bbox, args.cache_dir)
            sources.append(_source("services", meta))
        services = build_services(
            s_payload,
            bbox,
            proj,
            result.graph,
            ChunkSampler(chunks),
            b_payload if args.buildings else None,
            cfg.services,
        )
        result.report.summary["services"] = services.counts()
        result.report.summary["service_addresses"] = services.address_sources()
        # Storefronts (add-shop-signs) need buildings. A region that brings its own map inputs
        # (a generated district) has no shops unless it names a storefronts input too.
        storefronts = None
        sf_payload = {}
        if buildings is not None and (args.storefronts_json or not args.osm_json):
            if args.storefronts_json:
                sf_payload = json.loads(args.storefronts_json.read_text(encoding="utf-8"))
                sources.append(_source("storefronts", None, args.storefronts_json))
            else:
                sf_payload, meta = fetch_query(storefronts_query(bbox), bbox, args.cache_dir)
                sources.append(_source("storefronts", meta))
            storefronts = build_storefronts(sf_payload, bbox, proj, result.graph, buildings)
            result.report.summary["storefronts"] = storefronts.counts()
            result.report.summary["storefront_categories"] = storefronts.categories()
            if storefronts.narrow_faces:
                result.report.summary["storefront_narrow_faces"] = storefronts.narrow_faces
        result.report.summary["terrain"] = tstats
        overrides = Path("overrides.json")
        overrides_path = _pack_file(args.pack_out, overrides)
        if previous is not None:
            source = _pack_file(previous, overrides)
            if (
                source.is_file()
                and json.loads(source.read_text(encoding="utf-8")) != EMPTY_OVERRIDES
            ):
                _copy_extra(source, overrides_path)
        extras = getattr(args, "extras", None) or []
        for extra in extras:
            if extra.name == overrides.name:
                _copy_extra(extra, overrides_path)
        if buildings is not None:
            authored = {}
            if overrides_path.is_file():
                try:
                    authored = json.loads(overrides_path.read_text(encoding="utf-8"))
                except json.JSONDecodeError as exc:
                    parser_error(f"{overrides_path}: {exc}")
                invalid = next(load_schema(OVERRIDES_SCHEMA_PATH).iter_errors(authored), None)
                if invalid is not None:
                    parser_error(f"{overrides_path}: {invalid.json_path}: {invalid.message}")
            # Mapped doors (entrance=* nodes). A region with its own map inputs has none unless
            # it names an entrances input too.
            doors = []
            if args.entrances_json or not args.osm_json:
                if args.entrances_json:
                    e_payload = json.loads(args.entrances_json.read_text(encoding="utf-8"))
                    sources.append(_source("entrances", None, args.entrances_json))
                else:
                    e_payload, meta = fetch_query(entrances_query(bbox), bbox, args.cache_dir)
                    sources.append(_source("entrances", meta))
                doors = mapped_doors(e_payload, proj)
            try:
                bays = storefronts.bays if storefronts else []
                result.report.summary["buildings"].update(
                    build_entrances(
                        buildings,
                        result.graph,
                        bays,
                        parking.garages if parking else [],
                        authored.get("building_entrances", {}),
                        doors,
                    )
                )
            except ValueError as exc:
                parser_error(f"{overrides_path}: {exc}")
            result.report.summary["buildings"].update(
                build_facades(
                    buildings,
                    proj,
                    bays,
                    sf_payload.get("elements", []) + s_payload.get("elements", []),
                    authored.get("building_facades", {}),
                )
            )
        content = previous_manifest.get("content", [])
        required = {Path(entry["path"]) for entry in content}
        if previous is not None and (_pack_file(previous, Path(ADS_NAME))).is_file():
            required.add(Path(ADS_NAME))
        for rel in required:
            _pack_file(args.pack_out, rel)
        paths = write_pack(
            args.pack_out,
            args.pack_id,
            args.pack_name or title,
            args.pack_version,
            result.graph_dict,
            result.report.to_dict(),
            render_markdown(result.report, title),
            chunks,
            proj.frame,
            bbox,
            elevation_attribution_for(elevation),
            water,
            buildings,
            barriers,
            parking,
            bridges,
            vegetation,
            services,
            storefronts=storefronts,
            spawn=getattr(args, "spawn", None),
            yards=yards,
            border=border,
            border_result=result.border,
            license=getattr(args, "license", None),
            walls=walls,
            build=build_stamp(result.graph_dict["meta"]["sources"], importer_commit())
            if args.build_stamp
            else None,
            content_fields={
                key: previous_manifest[key]
                for key in ("schema_version", "content", "supported_modes", "max_descriptors")
                if key in previous_manifest
            },
        )
        if result.circuits.laps:
            paths["lap"] = args.pack_out / "lap.v0.json"
            dump_json(result.circuits.laps_dict(), paths["lap"])
        if showroom:
            paths["showroom"] = args.pack_out / "showroom.v0.json"
            dump_json({"schema_version": 0, "lots": showroom}, paths["showroom"])
        if previous is not None:
            stale -= {p.name for p in (*paths.values(), *extras)} | {str(r) for r in required}
            for name in sorted(stale):
                if (args.pack_out / name).is_file():
                    (args.pack_out / name).unlink()
                    print(f"removed {args.pack_out / name}: the map's race track no longer has one")
            _carry_extras(previous, args.pack_out, paths, required, stale)
        # Pack extras the importer does not produce (a lap timer, a gang's turf) ride along.
        for extra in extras:
            if extra.name == overrides.name:
                continue
            target = _pack_file(args.pack_out, Path(extra.name))
            _copy_extra(extra, target)
            paths[extra.stem] = target
        for rel in sorted(required):
            if not _pack_file(args.pack_out, rel).is_file():
                parser_error(
                    f"{args.pack_out / rel}: previous pack content file is missing after export"
                )
        print(f"terrain: {tstats}")
        print(f"barriers: {barriers.counts}")
        print(f"retaining walls: {walls.counts()}")
        print(f"bridges: {bridges.counts()}")
        print(f"vegetation: {vegetation.counts()}")
        print(f"services: {services.counts()}, addresses {services.address_sources()}")
        if storefronts is not None:
            print(f"storefronts: {storefronts.counts()}")
        if buildings is not None:
            print(
                f"buildings: {len(buildings.buildings)} footprints, heights {buildings.height_sources}"
            )
        if water is not None:
            print(f"water: {len(water.polygons)} polygons, {len(water.skipped)} skipped")
        if parking is not None:
            print(f"parking: {parking.counts()}")
    else:
        paths = write_outputs(result, args.out, title)
    s = result.report.summary
    print(
        f"nodes {s['nodes']}  edges {s['edges']}  length {s['total_length_km']} km  components {s['components']}"
    )
    print(
        f"dead ends {s['dead_ends']}  ramp problems {s['ramp_problems']}  traps {s['one_way_traps']}"
    )
    print(compare_transitions(result.report.transitions, transitions_before))
    for k, p in paths.items():
        print(f"{k}: {p}")
    return 0


def parser_error(message: str) -> None:
    raise SystemExit(f"error: {message}")


def _crop(args: argparse.Namespace) -> int:
    bbox = BBox.parse(args.bbox)
    data = OsmData.load(args.osm_json).crop(bbox)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(
        json.dumps(data.to_overpass_json(), indent=0, sort_keys=False) + "\n", encoding="utf-8"
    )
    print(f"wrote {len(data.ways)} ways, {len(data.nodes)} nodes to {args.out}")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="osm_import", description="OSM to Code 430 road graph.")
    parser.add_argument("-v", "--verbose", action="store_true")
    sub = parser.add_subparsers(dest="command")

    imp = sub.add_parser("import", help="Import a bbox (default command).")
    imp.add_argument("--bbox", help="S,W,N,E in WGS84 (or use --region)")
    imp.add_argument(
        "--region", type=Path, help="regions/<name>.json from the region picker: bbox, pack id, dem"
    )
    imp.add_argument("--out", type=Path, help="Output directory for graph and report")
    imp.add_argument(
        "--pack-out", type=Path, help="Write a complete map pack folder here instead of --out"
    )
    previous = imp.add_mutually_exclusive_group()
    previous.add_argument(
        "--previous", type=Path, help="Carry authored files from this previous pack folder"
    )
    previous.add_argument(
        "--no-previous", action="store_true", help="Skip carrying files from the previous pack"
    )
    imp.add_argument("--pack-id", default="code430.map", help="Pack id for pack.json")
    imp.add_argument("--pack-name", help="Pack display name (defaults to --title)")
    imp.add_argument("--pack-version", default="0.1.0")
    imp.add_argument(
        "--new-origin",
        action="store_true",
        help="Allow a re-export that moves the pack's map.origin (a breaking change)",
    )
    imp.add_argument(
        "--build-stamp",
        action="store_true",
        help="Record the importer commit and input snapshot times in pack.json `build`",
    )
    imp.add_argument(
        "--water",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="Fetch and write water polygons with --pack-out",
    )
    imp.add_argument(
        "--water-json", type=Path, help="Read this Overpass water JSON instead of fetching"
    )
    imp.add_argument(
        "--buildings",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="Fetch and write building footprints with --pack-out",
    )
    imp.add_argument(
        "--buildings-json", type=Path, help="Read this Overpass buildings JSON instead of fetching"
    )
    imp.add_argument(
        "--parking",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="Fetch and write parking lots and street bays with --pack-out",
    )
    imp.add_argument(
        "--parking-json", type=Path, help="Read this Overpass parking JSON instead of fetching"
    )
    imp.add_argument(
        "--osm-json", type=Path, help="Read this Overpass JSON file instead of fetching"
    )
    imp.add_argument(
        "--bridges-json",
        type=Path,
        help="Read this Overpass bridge-outline JSON instead of fetching",
    )
    imp.add_argument(
        "--services-json", type=Path, help="Read this Overpass services JSON instead of fetching"
    )
    imp.add_argument(
        "--storefronts-json",
        type=Path,
        help="Read this Overpass shops and retail-areas JSON instead of fetching",
    )
    imp.add_argument(
        "--entrances-json",
        type=Path,
        help="Read this Overpass entrance-nodes JSON instead of fetching",
    )
    imp.add_argument(
        "--vegetation-json",
        type=Path,
        help="Read this Overpass vegetation JSON instead of fetching",
    )
    imp.add_argument(
        "--facilities-json",
        type=Path,
        help="Read this Overpass motorsport-facility JSON instead of fetching",
    )
    imp.add_argument("--config", type=Path, help="Road class defaults JSON")
    imp.add_argument("--cache-dir", type=Path, default=DEFAULT_CACHE_DIR)
    imp.add_argument("--title", help="Title for the Markdown report")
    imp.add_argument(
        "--dem",
        choices=[*DEM_SOURCES, "synthetic", "flat", "none"],
        help="Elevation source (default: the region's, else hrdem)",
    )
    imp.set_defaults(func=_import)

    crop = sub.add_parser("crop", help="Cut a fixture out of an Overpass JSON file.")
    crop.add_argument("--osm-json", required=True, type=Path)
    crop.add_argument("--bbox", required=True)
    crop.add_argument("--out", required=True, type=Path)
    crop.set_defaults(func=_crop)

    argv = list(sys.argv[1:] if argv is None else argv)
    if argv and argv[0] not in ("import", "crop", "-h", "--help", "-v", "--verbose"):
        argv.insert(0, "import")
    elif (
        argv
        and argv[0] in ("-v", "--verbose")
        and len(argv) > 1
        and argv[1] not in ("import", "crop")
    ):
        argv.insert(1, "import")
    args = parser.parse_args(argv)
    if getattr(args, "command", None) == "import" and not (args.out or args.pack_out):
        parser.error("one of --out or --pack-out is required")
    if getattr(args, "command", None) == "import" and not (args.bbox or args.region):
        parser.error("one of --bbox or --region is required")
    logging.basicConfig(
        level=logging.DEBUG if args.verbose else logging.INFO,
        format="%(levelname)s %(name)s: %(message)s",
    )
    if not getattr(args, "func", None):
        parser.print_help()
        return 2
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
