"""The committed proving ground pack: built offline from the committed inputs (byte for byte,
bar floating-point slack in the yards and terrain), and holding one of every feature the game needs within a short drive of the spawn."""

from __future__ import annotations

import json
import math
from pathlib import Path

import numpy as np
import pytest
from shapely.geometry import LineString, Point, Polygon

from osm_import import __main__ as importer
from osm_import.png import read_rgb8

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
        if ya["fences"] != yb["fences"] or len(ya["yards"]) != len(yb["yards"]):
            return False
        for x, y in zip(ya["yards"], yb["yards"]):
            if x.keys() != y.keys():
                return False
            for k in x:
                if x[k] == y[k]:
                    continue
                if not isinstance(x[k], list) or abs(_area(x[k]) - _area(y[k])) > YARD_AREA_M2:
                    return False
        return True
    return False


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
        ("house", 700),
        ("semidetached_house", 350),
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
