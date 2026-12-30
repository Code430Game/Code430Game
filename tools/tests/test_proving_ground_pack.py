"""The committed proving ground pack: built offline from the committed inputs (byte for byte,
bar floating-point slack in the yards and terrain), and holding one of every feature the game needs within a short drive of the spawn."""

from __future__ import annotations

import heapq
import itertools
import json
import math
from collections import Counter
from pathlib import Path

import numpy as np
import pytest
from shapely.geometry import LineString, MultiLineString, Point, Polygon
from shapely.ops import polygonize, unary_union
from shapely.prepared import prep
from shapely.strtree import STRtree

from osm_import import __main__ as importer
from osm_import.facades import STYLES
from osm_import.png import read_rgb8
from proving_ground import dressing, layout

REPO = Path(__file__).resolve().parents[2]
PACK = REPO / "packs" / "proving-ground"
REGION = REPO / "regions" / "proving-ground.json"
# Floating-point geometry (GEOS cutting the yards, the terrain carved under them) comes out a
# little different from machine to machine: on x86 Linux (GitHub's runners), and between two
# arm64 Macs on different macOS releases (#184 regenerated the yards on one; another produced
# the earlier yards byte for byte, with the same locked packages). So the terrain and yards only
# have to be close everywhere; every other file must match byte for byte.
HEIGHT_STEPS = 2  # 16-bit height steps any terrain sample may be off by
HEIGHT_OUTLIERS = 4  # samples per chunk that may be off by more
CELL_COUNT_SLACK = 0.001  # share a terrain cell count over the whole map may differ by
# A corner right at the square limit counts either way, depending on the machine's last bit.
YARD_SLACK = {
    ".summary.yards.back_square": 3,
    ".summary.yards.back_angled": 3,
    ".summary.yards.fence_km": 0.02,
}
FENCE_POINT_M = 0.15  # yards are stored to 0.1 m, so a tie can move a point that far
YARD_AREA_M2 = 5.0  # how far a yard's pieces may differ in area


def _close_enough(rel: Path, fresh: bytes, committed: bytes) -> bool:
    """The terrain and yards the same within floating-point slack."""
    if rel.suffix == ".png" and rel.parts[0] == "terrain":
        ha, hb = read_rgb8(fresh).astype(np.int32), read_rgb8(committed).astype(np.int32)
        if ha.shape != hb.shape:
            return False
        d = np.abs((ha[..., 0] * 256 + ha[..., 1]) - (hb[..., 0] * 256 + hb[..., 1]))
        return int((d > HEIGHT_STEPS).sum()) <= HEIGHT_OUTLIERS
    if rel.name == "yards.v0.json":
        ya, yb = json.loads(fresh), json.loads(committed)
        if not _same_fences(ya["fences"], yb["fences"]) or len(ya["yards"]) != len(yb["yards"]):
            return False
        for x, y in zip(ya["yards"], yb["yards"]):
            if x.keys() != y.keys():
                return False
            for k in x:
                if x[k] == y[k]:
                    continue
                if k in ("path", "frontage"):
                    if not _same_lines(x[k], y[k]):
                        return False
                elif not isinstance(x[k], list) or abs(_area(x[k]) - _area(y[k])) > YARD_AREA_M2:
                    return False
        return True
    return False


def _same_lines(fresh: list, committed: list) -> bool:
    """A yard's path (one line) or frontage (several), nowhere further apart than a stored step."""
    if not fresh or not committed:
        return fresh == committed
    if not isinstance(fresh[0][0], list):
        fresh, committed = [fresh], [committed]
    return MultiLineString(fresh).hausdorff_distance(MultiLineString(committed)) <= FENCE_POINT_M


def _same_fences(fresh: list, committed: list) -> bool:
    """The same fences, nowhere further apart than one step of the stored decimals."""
    return [f["id"] for f in fresh] == [f["id"] for f in committed] and all(
        _same_lines(f["points"], g["points"]) for f, g in zip(fresh, committed, strict=True)
    )


def _report_differences(fresh: object, committed: object, at: str = "") -> list[str]:
    """Where two validation reports differ; its terrain cell counts get the terrain's slack."""
    if isinstance(fresh, dict) and isinstance(committed, dict):
        return [
            d
            for k in sorted({*fresh, *committed})
            for d in _report_differences(fresh.get(k), committed.get(k), f"{at}.{k}")
        ]
    if (
        at.startswith(".summary.terrain.cells_")
        and abs(fresh - committed) <= CELL_COUNT_SLACK * committed
    ):
        return []
    if at in YARD_SLACK and abs(fresh - committed) <= YARD_SLACK[at]:
        return []
    return [] if fresh == committed else [f"{at}: {fresh} != {committed}"[:200]]


def _area(polygons: list) -> float:
    return sum(Polygon(p[0], p[1:]).area for p in polygons)


def _load(name: str) -> dict:
    return json.loads((PACK / name).read_text(encoding="utf-8"))


def test_the_generated_district_is_not_labelled_as_openstreetmap_data():
    manifest = _load("pack.json")
    assert manifest["license"] == "CC-BY-SA-4.0"
    assert not any("OpenStreetMap" in line for line in manifest["attribution"])


def test_pack_has_a_vacant_storefront_on_park_road() -> None:
    """The proving ground import preserves a For Lease bay on the turf's street."""
    bays = _load("storefronts.v0.json")["bays"]
    assert any(bay["kind"] == "vacant" and bay.get("street") == "Park Road" for bay in bays)


def test_the_inlet_street_shops_open_on_it() -> None:
    """Their buildings reach through to the next street, but their address is the inlet."""
    bays = _load("storefronts.v0.json")["bays"]
    assert len({b["building"] for b in bays if b.get("street") == "Weaver Court"}) >= 6


def test_pack_reserves_entrances_for_houses_and_storefronts() -> None:
    buildings = {b["id"]: b for b in _load("buildings.v0.json")["buildings"]}
    bays = _load("storefronts.v0.json")["bays"]
    for building in buildings.values():
        if "house" in building:
            assert building["entrance"]["point"] == building["house"]["door"]
        ring = building["rings"][0]
        ends = {}
        for edge, lo, hi, _ in building["reserved"]:
            assert (
                ends.get(edge, 0)
                <= lo
                < hi
                <= math.dist(ring[edge], ring[(edge + 1) % len(ring)]) + 1e-6
            )
            ends[edge] = hi
    assert all(buildings[bay["building"]]["entrance"] for bay in bays)
    vacant = next(bay for bay in bays if bay["kind"] == "vacant" and bay["street"] == "Park Road")
    entrance = buildings[vacant["building"]]["entrance"]
    assert LineString([vacant["a"], vacant["b"]]).distance(Point(entrance["point"])) < 0.02


def test_committed_pack_matches_a_fresh_import(tmp_path: Path, monkeypatch: pytest.MonkeyPatch):
    """The whole pipeline from the committed inputs, offline, gives the committed pack."""

    def no_network(*_args, **_kwargs):
        raise AssertionError("the proving ground import must not touch the network")

    monkeypatch.setattr(importer, "fetch_query", no_network)
    monkeypatch.setattr(importer, "fetch_bbox", no_network)
    out = tmp_path / "pack"
    argv = ["--region", str(REGION), "--pack-out", str(out), "--pack-version", "0.1.0"]
    assert importer.main(argv) == 0
    fresh = sorted(p.relative_to(out) for p in out.rglob("*") if p.is_file())
    committed = sorted(
        p.relative_to(PACK)
        for p in PACK.rglob("*")
        if p.is_file() and "chunks" not in p.parts and p.name != "build.json"
    )
    assert fresh == committed
    differs = []
    for rel in committed:
        a, b = (out / rel).read_bytes(), (PACK / rel).read_bytes()
        if a == b or _close_enough(rel, a, b):
            continue
        if rel.name == "validation_report.json":
            differs += [f"{rel}{d}" for d in _report_differences(json.loads(a), json.loads(b))]
            continue
        differs.append(str(rel))
    assert not differs, f"{', '.join(differs)} differ; run scripts/regen-proving-ground.sh"


def test_pack_has_one_of_everything():
    graph = _load("road_graph.v0.json")
    edges = graph["edges"]
    classes = {e["class"] for e in edges}
    assert {
        "motorway",
        "motorway_link",
        "secondary",
        "tertiary",
        "residential",
        "parking",
        "service",
    } <= classes
    assert any(e["bus"] == "only" for e in edges), "a bus-only street"
    assert any(e["bus"] == "lane" for e in edges), "a reserved bus lane"
    assert len(graph["bus_stops"]) >= 3
    assert any(e["oneway"] and e["class"] == "residential" for e in edges), "the one-way pair"
    assert any("Circle" in (e["name"] or "") for e in edges), "the roundabout"
    assert any(e["bridge"] and e["class"] == "motorway" for e in edges), "the viaduct"
    assert any(e["bridge"] and e["class"] in ("residential", "tertiary") for e in edges), (
        "a street bridge"
    )
    assert any(e["shoulder_right_m"] > 0 for e in edges if e["class"] == "motorway"), "shoulders"
    controls = {n["control"] for n in graph["nodes"]}
    assert "signals" in controls
    assert any(e["control_from"] == "stop" or e["control_to"] == "stop" for e in edges), (
        "stop signs"
    )
    kinds = {w["kind"] for w in graph["pedestrian_ways"]}
    assert {"sidewalk", "crossing", "cycleway", "steps", "footway"} <= kinds
    assert any(w.get("profile") == "tunnel" for w in graph["pedestrian_ways"]), "the underpass"
    assert any(e.get("profile") == "tunnel" for e in edges), "the car tunnel"
    report = _load("validation_report.json")
    assert report["summary"]["components"] == 1
    assert report["summary"]["one_way_traps"] == 0
    assert report["summary"]["ramp_problems"] == 0
    assert report["elevation"]["inferred_bridges"] == []
    assert report["elevation"]["clearance_shortfalls"] == []
    assert report["elevation"]["edges_over_grade"] == []
    dead = report["dead_ends"]
    assert dead["bbox_edge"] == dead["likely_real"] == dead["suspicious"] == []
    bridges = _load("bridges.v0.json")["bridges"]
    assert {b["kind"] for b in bridges} >= {"over_water"}
    deck = sum(e["length_m"] for e in edges if e["bridge"] and e["class"] == "motorway")
    assert deck > 5000.0, "the raised highway, both carriageways"
    parking = _load("parking.v0.json")
    assert {lot["kind"] for lot in parking["lots"]} >= {"surface", "multi-storey"}
    assert parking["bays"], "kerb parking bays"
    assert {g["tier"] for g in parking["garages"]} == {"garage", "door"}, "both garage kinds"
    assert any(lot["aisles"] for lot in parking["lots"])
    services = _load("services.v0.json")["places"]
    assert {p["kind"] for p in services} == {
        "police",
        "hospital",
        "fire_station",
        "helipad",
        "ambulance",
    }
    veg = _load("vegetation.v0.json")
    source = veg["columns"].index("source")
    assert {t[source] for t in veg["trees"]} >= {"tagged", "row", "scatter"}
    assert veg["bushes"]
    assert _load("water.v0.json")["polygons"]
    buildings = _load("buildings.v0.json")["buildings"]
    assert {b["kind"] for b in buildings} >= {"house", "apartments", "retail", "office", "hospital"}
    assert any(b["shopfront"] for b in buildings)
    barriers = _load("barriers.v0.json")["barriers"]
    assert any(b["kind"] == "parapet" for b in barriers)
    assert (PACK / "lap.v0.json").exists() and (PACK / "turf.v0.json").exists()


def test_services_are_a_short_drive_from_the_spawn():
    spawn = _load("pack.json")["map"]["spawn"]
    places = _load("services.v0.json")["places"]
    for kind in ("police", "hospital", "fire_station", "helipad", "ambulance"):
        place = next(p for p in places if p["kind"] == kind)
        x, _y, z = place["at"]
        assert math.dist((x, z), (spawn["x"], spawn["z"])) < 600.0, kind


def test_spawn_and_start_line_are_on_the_loop():
    graph = _load("road_graph.v0.json")
    lap = _load("lap.v0.json")["laps"][0]
    spawn = _load("pack.json")["map"]["spawn"]
    loop = [e for e in graph["edges"] if e["name"] in lap["loop_names"]]
    assert loop

    def near_loop(x: float, z: float, within: float) -> bool:
        for e in loop:
            line = LineString([(p[0], p[2]) for p in e["polyline"]])
            if line.distance(Point(x, z)) <= within:
                return True
        return False

    assert near_loop(spawn["x"], spawn["z"], 25.0)
    assert near_loop(lap["start"]["x"], lap["start"]["z"], 25.0)
    assert spawn["heading_deg"] == 180.0, "the car starts heading south down the vertical"


def test_pack_is_dressed_as_a_town():
    """update-proving-ground-dressing: buildings on every grid and tree rows on the avenues,
    counted on the committed pack."""
    buildings = _load("buildings.v0.json")["buildings"]
    kinds: dict[str, int] = {}
    for b in buildings:
        kinds[b["kind"]] = kinds.get(b["kind"], 0) + 1
    assert len(buildings) >= 2300, len(buildings)
    for kind, need in (
        ("house", 450),
        ("semidetached_house", 300),
        ("terrace", 700),
        ("retail", 350),
        ("apartments", 350),
        ("office", 60),
        ("warehouse", 20),
    ):
        assert kinds.get(kind, 0) >= need, (kind, kinds.get(kind, 0))
    assert sum(1 for b in buildings if b["height_m"] >= 30.0) >= 3, "towers"
    veg = _load("vegetation.v0.json")
    source = veg["columns"].index("source")
    rows = sum(1 for t in veg["trees"] if t[source] == "row")
    tagged = sum(1 for t in veg["trees"] if t[source] == "tagged")
    assert rows >= 600, rows
    assert tagged >= 500, tagged
    graph = _load("road_graph.v0.json")
    driveways = sum(
        1 for e in graph["edges"] if e["class"] == "parking" or e.get("service") == "driveway"
    )
    assert driveways >= 100 or sum(1 for e in graph["edges"] if e["class"] == "service") >= 100


def test_pack_has_the_minor_streets_and_frontage_roads():
    """update-playground: the plan's new streets, and town-sized blocks, on the committed pack."""
    graph = _load("road_graph.v0.json")
    edges = graph["edges"]
    residential = [e for e in edges if e["class"] == "residential"]
    assert len(residential) >= 400, len(residential)
    names = {e["name"] for e in edges if e["name"]}
    for name in (
        "Viaduct Road North",
        "Viaduct Road South",
        "Viaduct Lane",
        "River Lane",
        "Elm Road",
        "Quay Avenue",
        "Hollow Avenue",
        "Terrace Avenue",
        "Harbour Street",
        "South Parade",
        "Railway Crescent",
        "Under Street",
    ):
        assert name in names, name
    report = _load("validation_report.json")
    assert report["dead_ends"]["likely_real"] == []


def test_every_road_reaches_every_other():
    """update-playground, Roads Stay Inside: one component, no trap, and in legal directions."""
    summary = _load("validation_report.json")["summary"]
    assert summary["largest_scc_nodes"] == summary["nodes"]
    b = _load("road_graph.v0.json")["edges"]
    for e in b:
        for x, _, z in e["polyline"]:
            assert abs(x) < layout.HALF_W and layout.TOP_Z < z < layout.BOTTOM_Z, e["name"]


def test_the_rail_strip_is_clear():
    """update-playground, Rail Corridor: no building, yard, tree or parking lot inside it."""
    rail = layout.plan()["rail"]
    lines = [LineString([tuple(p) for p in run["points"]]) for run in rail["track"]]
    strip = prep(unary_union(lines).buffer(rail["corridor_half_m"]))
    veg = _load("vegetation.v0.json")
    x, z = veg["columns"].index("x"), veg["columns"].index("z")
    assert [t for t in veg["trees"] if strip.contains(Point(t[x], t[z]))] == []
    for b in _load("buildings.v0.json")["buildings"]:
        assert not strip.intersects(Polygon(b["rings"][0])), b["id"]
    for y in _load("yards.v0.json")["yards"]:
        for part in ("front", "side", "back"):
            assert not any(strip.intersects(Polygon(q[0])) for q in y[part]), y["house"]
    for lot in _load("parking.v0.json")["lots"]:
        assert not strip.intersects(Polygon(lot["rings"][0])), lot


# The typical block's short side in each area, and how many may be bigger than BIG_BLOCK_M
# (the services, Cross Garage, the greens, the park, the turf and the interchanges).
BLOCKS = {"main": (90.0, 7), "west": (80.0, 1), "city": (100.0, 1), "south": (100.0, 9)}
BIG_BLOCK_M = 110.0


def test_blocks_are_town_sized():
    """The human: "a lot of oddly large blocks with a lot of gaps"."""
    streets = [
        LineString([(p[0], p[2]) for p in e["polyline"]])
        for e in _load("road_graph.v0.json")["edges"]
        if e["class"] in ("residential", "tertiary", "secondary") and not e["tunnel"]
    ]
    short: dict[str, list[float]] = {zone: [] for zone in BLOCKS}
    for block in polygonize(unary_union(streets)):
        ring = block.minimum_rotated_rectangle.exterior.coords
        at = block.representative_point()
        side = min(math.dist(ring[0], ring[1]), math.dist(ring[1], ring[2]))
        short[dressing.zone_of((at.x, at.y))].append(side)
    for zone, (typical, big) in BLOCKS.items():
        sides = sorted(short[zone])
        assert sides[len(sides) // 2] <= typical + 1.0, (zone, sides)
        assert sum(s > BIG_BLOCK_M + 1.0 for s in sides) <= big, (zone, sides)


def test_the_lap_closes_and_crosses_itself_once():
    """One way round from the start line and back: street level through the roundabout, over the
    river twice, over the lap's own street once, about five kilometres."""
    lap = _load("lap.v0.json")["laps"][0]
    edges = [e for e in _load("road_graph.v0.json")["edges"] if e["name"] in lap["loop_names"]]
    outs: dict[str, list] = {}
    for e in edges:
        outs.setdefault(e["from"], []).append((e["to"], e["polyline"], e))
        if not e["oneway"]:
            outs.setdefault(e["to"], []).append((e["from"], e["polyline"][::-1], e))
    # The shortest way from the start line round to it again, on the lap's own roads.
    start = Point(lap["start"]["x"], lap["start"]["z"])
    first = min(
        (e for e in edges if e["oneway"] and e["polyline"][0][2] < e["polyline"][-1][2]),
        key=lambda e: LineString([(p[0], p[2]) for p in e["polyline"]]).distance(start),
    )
    heap = [(first["length_m"], 0, first["to"], [first["polyline"]], [first["name"]])]
    done: set[str] = set()
    count = 0
    while heap:
        far, _, node, lines, names = heapq.heappop(heap)
        if node == first["from"]:
            break
        if node in done:
            continue
        done.add(node)
        for to, line, e in outs.get(node, []):
            count += 1
            heapq.heappush(
                heap, (far + e["length_m"], count, to, [*lines, line], [*names, e["name"]])
            )
    assert node == first["from"], "the lap does not close"
    points = [(p[0], p[2]) for line in lines for p in line]
    length = sum(math.dist(a, b) for a, b in itertools.pairwise(points))
    assert 5000.0 < length < 5400.0, length
    assert "Loop Circle" in names
    path = LineString(points)
    assert not path.is_simple, "the figure eight crosses itself"
    river = [layout.river_centre(p[0]) - p[1] for p in points]
    assert sum(a * b < 0.0 for a, b in itertools.pairwise(river)) == 2


def test_stop_signs_hold_the_side_street_at_the_through_road():
    graph = _load("road_graph.v0.json")
    through = {
        n
        for e in graph["edges"]
        if e["class"] in ("secondary", "tertiary")
        for n in (e["from"], e["to"])
    }
    stops = [
        (e["name"], e[end])
        for e in graph["edges"]
        if e["class"] == "residential"
        for end in ("from", "to")
        if e[f"control_{end}"] == "stop"
    ]
    assert len(stops) > 60
    assert [s for s in stops if s[1] not in through] == []


def test_the_facades_are_varied():
    """Every style is built, no style takes over the streets without houses, and shops,
    offices and flats carry colours."""
    styles = Counter(
        b["facade"]["style"]
        for b in _load("buildings.v0.json")["buildings"]
        if b["facade"]["style"] != "house"
    )
    total = sum(styles.values())
    assert min(styles[s] for s in STYLES if s != "house") >= 15, styles
    assert max(styles.values()) < 0.5 * total, styles
    tinted = [b for b in _load("buildings.v0.json")["buildings"] if b["facade"]["colour"]]
    assert len(tinted) > 0.4 * total
    assert len({b["facade"]["colour"] for b in tinted}) >= 10


def test_every_building_has_a_door_with_room_in_front():
    buildings = _load("buildings.v0.json")["buildings"]
    walls = STRtree([Polygon(b["rings"][0]) for b in buildings])
    blocked = []
    for i, b in enumerate(buildings):
        (x, z), (ox, oz) = b["entrance"]["point"], b["entrance"]["outward"]
        step = LineString([(x + ox * 0.3, z + oz * 0.3), (x + ox * 1.5, z + oz * 1.5)])
        if any(j != i for j in walls.query(step, predicate="intersects")):
            blocked.append((b["id"], x, z))
    assert blocked == []
