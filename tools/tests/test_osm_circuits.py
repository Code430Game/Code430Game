"""Race circuits: loops, names, start lines and the showroom (add-race-tracks)."""

import json

import pytest
from osm_helpers import BBOX, ll, make_data

from osm_import.circuits import build_facilities, showroom_lots
from osm_import.elevation import hrdem_tiles
from osm_import.parking import ParkingLot
from osm_import.pipeline import load_cfg, run_pipeline
from osm_import.projection import Projector

RACE = {"highway": "raceway", "oneway": "yes"}
SQUARE = [(0, 0), (300, 0), (300, 200), (0, 200)]


def facility(name, x0, z0, x1, z1, osm_id=1, **tags):
    ring = [(x0, z0), (x1, z0), (x1, z1), (x0, z1), (x0, z0)]
    points = [dict(zip(("lat", "lon"), ll(*p), strict=True)) for p in ring]
    tags = {"name": name, **(tags or {"leisure": "sports_centre"})}
    return {"type": "way", "id": osm_id, "tags": tags, "geometry": points}


def run(ways, facilities=(), node_tags=None):
    cfg, name = load_cfg(None)
    proj = Projector.for_bbox(BBOX)
    data = make_data(ways, node_tags)
    found = build_facilities({"elements": list(facilities)}, proj)
    return run_pipeline(data, BBOX, cfg, name, proj=proj, facilities=found)


def split_loop(**names):
    """The square as four one-way pieces, named by side."""
    out = []
    for k, side in enumerate(("top", "right", "bottom", "left")):
        tags = dict(RACE, **({"name": names[side]} if side in names else {}))
        out.append((k + 1, [SQUARE[k], SQUARE[(k + 1) % 4]], tags))
    return out


def test_a_raceway_is_a_wide_one_way_road():
    r = run([(1, [*SQUARE, SQUARE[0]], {"highway": "raceway"})])
    e = next(iter(r.graph.edges.values()))
    assert (e.oneway, e.lanes_forward, e.lanes_backward, e.speed_kph) == (True, 3, 0, 200)
    assert e.width_m == pytest.approx(10.5)


@pytest.mark.parametrize(
    ("tags", "kept"),
    [
        ({"access": "private"}, True),
        ({"sport": "motor;karting"}, True),
        ({"sport": "horse_racing"}, False),
        ({"sport": "bmx"}, False),
    ],
)
def test_only_car_tracks_are_roads(tags, kept):
    r = run(
        [
            (1, [*SQUARE, SQUARE[0]], RACE | tags),
            (2, [(0, 300), (200, 300)], {"highway": "residential"}),
        ]
    )
    assert any(e.road_class == "raceway" for e in r.graph.edges.values()) is kept


def test_pieces_take_the_facility_and_loop_names():
    r = run(split_loop(top="Main Straight"), [facility("Test Park", -50, -50, 350, 250)])
    names = {e.osm_way_id: e.name for e in r.graph.edges.values()}
    assert names == {1: "Main Straight", 2: "Test Park", 3: "Test Park", 4: "Test Park"}
    assert {e.circuit for e in r.graph.edges.values()} == {"Test Park"}
    (lap,) = r.circuits.laps
    assert (lap["id"], lap["name"]) == ("test-park", "Test Park")
    assert lap["loop_names"] == ["Main Straight", "Test Park"]


def test_the_smallest_facility_wins():
    outer = facility("Outer", -100, -100, 380, 280, 1)
    inner = facility("Inner", -20, -20, 320, 220, 2, sport="motor")
    r = run(split_loop(), [outer, inner])
    assert {e.circuit for e in r.graph.edges.values()} == {"Inner"}


def test_a_loop_outside_any_facility():
    (lap,) = run(split_loop()).circuits.laps
    assert (lap["id"], lap["name"], lap["loop_names"]) == (
        "race-track",
        "Race track",
        ["Race track"],
    )
    (lap,) = run(split_loop(right="Short", top="Long Side")).circuits.laps
    assert lap["name"] == "Long Side"


def test_a_short_cut_is_not_the_loop():
    # The short cut leaves the corner straighter than the loop does; the loop is one OSM way.
    loop = [(0, 0), (150, 0), (300, 0), (300, 200), (150, 200), (0, 200), (0, 0)]
    ways = [(1, loop, dict(RACE, name="T")), (2, [(150, 0), (150, 200)], dict(RACE, name="T"))]
    r = run(ways)
    (found,) = r.circuits.loops
    assert found.length_m == pytest.approx(1000, rel=0.01)
    assert {eid.split(".")[0] for eid, _ in found.steps} == {"w1"}


def test_an_open_raceway_has_no_lap():
    assert run([(1, SQUARE, RACE)]).circuits.laps == []


def test_the_line_is_where_the_pits_rejoin_and_pits_stay_unnamed():
    loop = [(0, 0), (60, 0), (220, 0), (300, 0), (300, 200), (0, 200), (0, 0)]
    pit = [(60, 0), (80, 20), (200, 20), (220, 0)]
    for tags in ({"name": "Pit Lane"}, {"raceway": "pit_lane"}):
        r = run([(1, loop, RACE), (2, pit, dict(RACE, **tags))])
        (lap,) = r.circuits.laps
        exit_x, exit_z = Projector.for_bbox(BBOX).to_local(*ll(220, 0))
        assert lap["start"]["x"] == pytest.approx(exit_x, abs=0.5)
        assert lap["start"]["z"] == pytest.approx(exit_z, abs=0.5)
        assert lap["direction"]["x"] == pytest.approx(1.0, abs=0.01)
        assert lap["half_width_m"] == pytest.approx(7.25)
        pits = [e for e in r.graph.edges.values() if e.osm_way_id == 2]
        assert [e.name for e in pits] == [tags.get("name")]
        assert "Pit Lane" not in lap["loop_names"]


def test_a_mapped_line_wins_and_no_pits_means_the_longest_straight():
    ways = [(1, [(0, 0), (100, 0), (300, 0), (300, 200), (0, 200), (0, 0)], RACE)]
    proj = Projector.for_bbox(BBOX)
    (lap,) = run(ways).circuits.laps
    middle = proj.to_local(*ll(150, 0)), proj.to_local(*ll(150, 200))
    assert min(abs(lap["start"]["x"] - m[0]) + abs(lap["start"]["z"] - m[1]) for m in middle) < 1.5
    (lap,) = run(ways, node_tags={1001: {"name": "Start/Finish"}}).circuits.laps
    assert lap["start"]["x"] == pytest.approx(proj.to_local(*ll(100, 0))[0], abs=0.5)


def test_two_loops_of_one_circuit_get_their_own_ids():
    small = [(320, 0), (400, 0), (400, 80), (320, 80), (320, 0)]
    r = run(
        [(1, [*SQUARE, SQUARE[0]], RACE), (2, small, RACE)],
        [facility("Twin", -50, -50, 440, 250)],
    )
    assert [lap["id"] for lap in r.circuits.laps] == ["twin", "twin-2"]


def test_an_id_already_used_by_a_loops_own_name_is_skipped():
    def ring(x, z, size):
        return [(x, z), (x + size, z), (x + size, z + size), (x, z + size), (x, z)]

    ways = [
        (1, ring(0, 0, 200), dict(RACE, name="Twin")),
        (2, ring(220, 0, 150), dict(RACE, name="Twin")),
        (3, ring(0, 220, 100), dict(RACE, name="Twin-2")),
    ]
    assert [lap["id"] for lap in run(ways).circuits.laps] == ["twin", "twin-2", "twin-2-2"]


def test_a_straighter_pit_lane_is_not_the_loop():
    pit = [(300, 0), (340, 0), (340, 200), (300, 200)]
    r = run([*split_loop(), (5, pit, dict(RACE, raceway="pit_lane"))])
    (found,) = r.circuits.loops
    assert {eid.split(".")[0] for eid, _ in found.steps} == {"w1", "w2", "w3", "w4"}
    # "Pit Straight" is a piece of the track, not the lane.
    r = run([*split_loop(top="Pit Straight"), (5, pit, dict(RACE, raceway="pit_lane"))])
    assert "Pit Straight" in r.circuits.laps[0]["loop_names"]


def test_a_mark_on_the_road_in_is_not_the_loops_start():
    # One way: a road in from the west, then the loop.
    way = [(-100, 0), (-50, 0), (0, 0), (150, 0), (300, 0), (300, 200), (0, 200), (0, 0)]
    plain = run([(1, way, RACE)]).circuits.laps[0]["start"]
    marked = run([(1, way, RACE)], node_tags={1001: {"name": "Start/Finish"}})
    assert marked.circuits.laps[0]["start"] == plain
    on_loop = run([(1, way, RACE)], node_tags={1003: {"name": "Start/Finish"}})
    at = Projector.for_bbox(BBOX).to_local(*ll(150, 0))
    assert on_loop.circuits.laps[0]["start"]["x"] == pytest.approx(at[0], abs=0.5)


def lot(lot_id, osm_id, x0, z0, x1, z1, kind="surface"):
    proj = Projector.for_bbox(BBOX)
    ring = [proj.to_local(*ll(*p)) for p in ((x0, z0), (x1, z0), (x1, z1), (x0, z1))]
    return ParkingLot(
        lot_id, kind, None, None, None, None, None, None, (1, 0), 0, [ring], [], [], osm_id
    )


def test_the_showroom_is_the_paddock_largest_lot_first():
    r = run(split_loop(), [facility("Test Park", -50, -50, 350, 250)])
    lots = [
        lot("b", 9, 20, 20, 60, 40),
        lot("a", 4, 20, 60, 60, 80),
        lot("big", 7, 100, 50, 200, 150),
        lot("outside", 2, 360, 0, 440, 100),
        lot("under", 3, 100, 50, 200, 150, "underground"),
    ]
    assert showroom_lots(r.circuits, lots) == ["big", "a", "b"]
    assert showroom_lots(run(split_loop()).circuits, lots) == []


def test_elevation_comes_from_the_mosaic_file_over_the_region():
    ottawa, calabogie = (
        (1_516_000, -170_000, 1_520_000, -166_000),
        (1_439_000, -206_000, 1_441_000, -204_000),
    )
    assert [u.rsplit("/", 1)[1] for u in hrdem_tiles(ottawa, 2.0)] == ["9_2-mosaic-2m-dtm.tif"]
    assert [u.rsplit("/", 1)[1] for u in hrdem_tiles(calabogie, 1.0)] == ["8_2-mosaic-1m-dtm.tif"]
    across = (1_499_000, -1000, 1_501_000, 1000)
    assert len(hrdem_tiles(across, 1.0)) == 4


def test_no_source_data_names_the_source(tmp_path):
    import numpy as np
    import rasterio
    from rasterio.transform import from_origin

    from osm_import.elevation import hrdem_source

    proj = Projector.for_bbox(BBOX)
    tif = tmp_path / "empty.tif"
    with rasterio.open(
        tif,
        "w",
        driver="GTiff",
        width=300,
        height=300,
        count=1,
        dtype="float32",
        nodata=-1.0,
        crs=proj.frame.crs,
        transform=from_origin(
            proj.frame.origin_easting - 1500, proj.frame.origin_northing + 1500, 10, 10
        ),
    ) as out:
        out.write(np.full((300, 300), -1.0, dtype="float32"), 1)
    with pytest.raises(RuntimeError, match=r"hrdem-1m.*--dem hrdem or flat"):
        hrdem_source(
            BBOX, proj, tmp_path / "c", url=str(tif), res=10.0, margin=0.0, kind="hrdem-1m"
        )


def test_the_showroom_schema_takes_the_file():
    from pack_tools.validate import SHOWROOM_SCHEMA_PATH, load_schema

    schema = load_schema(SHOWROOM_SCHEMA_PATH)
    assert not list(schema.iter_errors(json.loads('{"schema_version": 0, "lots": ["w1.0"]}')))
    assert list(schema.iter_errors({"schema_version": 0, "lots": []}))
