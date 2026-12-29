import math

import numpy as np
import pytest
from shapely.geometry import Polygon

from osm_import.graph import PedestrianWay, Point, RoadEdge, RoadGraph, RoadNode
from osm_import.junctions import JunctionSurface
from osm_import.pack import (
    FLAT_MARGIN_M,
    ROUND,
    SAMPLES_PER_CHUNK,
    SQUARE,
    SQUARE_A,
    SQUARE_B,
    TERRAIN_RES_M,
    ChunkTerrain,
    _distance_field,
    _road_footprints,
    lift_buried_paths,
)
from osm_import.underpasses import (
    CEILING_SLAB_M,
    CLEARANCE_M,
    FOOTPRINT_PAD_M,
    RAMP_GRADE,
    ROAD_HEADROOM_M,
    ROAD_MIN_COVER_M,
    ROAD_TOP_STEP_M,
    ROOF_GAP_M,
    TERRAIN_MARGIN_M,
    TUNNEL_MARGIN_M,
    dig_road_tunnels,
    dig_underpasses,
)


def _way(wid, pts, kind="footway", covered=False):
    return PedestrianWay(
        wid, [(x, y, z) for x, y, z in pts], "footway", 1, None, kind, 2.0, covered
    )


def _graph(ways, road_y=None):
    edges = {}
    nodes = {}
    if road_y is not None:
        nodes = {
            "a": RoadNode("a", (10, road_y, -50), [1]),
            "b": RoadNode("b", (10, road_y, 50), [2]),
        }
        edges["r"] = RoadEdge(
            "r",
            "a",
            "b",
            [(10, road_y, -50), (10, road_y, 50)],
            "secondary",
            1,
            1,
            False,
            50,
            14.0,
            0,
            False,
            False,
            "Over",
            9,
            [],
        )
    return RoadGraph(nodes, edges, ways)


def test_covered_way_under_a_road_becomes_a_tunnel_with_ramps():
    west = _way("p1", [(-60, 70, 0), (0, 70, 0)])
    tunnel = _way("p2", [(0, 70, 0), (20, 70, 0)], covered=True)
    east = _way("p3", [(20, 70, 0), (24, 70, 0)], kind="steps")
    g = _graph([west, tunnel, east], road_y=70.0)
    stats = dig_underpasses(g, lambda x, z: 70.0)
    assert stats == {"tunnels": 1, "uncovered": 0}
    floor = 70.0 - CLEARANCE_M
    assert tunnel.profile == "tunnel"
    assert [round(p[1], 3) for p in tunnel.polyline] == [round(floor, 3)] * 2
    assert tunnel.top == [70.0 - CEILING_SLAB_M] * 2
    # The long approach meets the floor, tops out after rise / grade, and keeps its far end.
    assert west.profile == "trench"
    assert west.underpass_ramp and east.underpass_ramp  # the ground along both is cut away
    assert not tunnel.underpass_ramp
    assert west.polyline[-1][1] == floor
    assert len(west.polyline) == 3
    top_out = west.polyline[1]
    assert abs(top_out[0] - (0 - CLEARANCE_M / RAMP_GRADE)) < 1e-6
    assert abs(top_out[1] - 70.0) < 1e-6
    assert west.polyline[0][1] == 70.0
    # Short stairs climb at the stairs grade and stay below their own heights.
    assert east.polyline[0][1] == floor
    assert floor < east.polyline[1][1] <= 70.0


def test_covered_way_with_nothing_above_is_opened_and_its_approaches_meet_it():
    west = _way("p1", [(-30, 66, 0), (0, 66, 0)])
    under = _way("p2", [(0, 63, 0), (20, 63.5, 0)], kind="path", covered=True)
    g = _graph([west, under])
    stats = dig_underpasses(g, lambda x, z: 63.0)
    assert stats == {"tunnels": 0, "uncovered": 1}
    assert under.covered is False and under.profile == ""
    assert west.polyline[-1][1] == 63.0
    assert west.polyline[0][1] == 66.0


def test_covered_way_joining_nothing_is_left_alone():
    lone = _way("p2", [(0, 70, 0), (20, 70, 0)], covered=True)
    g = _graph([lone], road_y=70.0)
    assert dig_underpasses(g, lambda x, z: 70.0) == {"tunnels": 0, "uncovered": 0}
    assert lone.covered and lone.profile == ""


def test_terrain_margin_is_narrow_for_dug_ways_and_default_elsewhere():
    west = _way("p1", [(-60, 70, 0), (0, 70, 0)])
    tunnel = _way("p2", [(0, 70, 0), (20, 70, 0)], covered=True)
    other = _way("p9", [(100, 70, 0), (140, 70, 0)])
    g = _graph([west, tunnel, other], road_y=70.0)
    dig_underpasses(g, lambda x, z: 70.0)
    ground, _bridges = _road_footprints(g)
    margins = {seg[0]: seg[7] for seg in ground}
    assert margins[0] == TUNNEL_MARGIN_M  # the tunnel
    assert margins[-60] == TERRAIN_MARGIN_M  # its ramp
    assert margins[100] == FLAT_MARGIN_M


def _road(points: list[Point], layer: int = 0) -> RoadGraph:
    edge = RoadEdge(
        "road",
        "a",
        "b",
        points,
        "residential",
        1,
        1,
        False,
        40,
        2.0,
        layer,
        False,
        layer < 0,
        None,
        1,
        [],
    )
    return RoadGraph(
        {node: RoadNode(node, point, []) for node, point in zip(("a", "b"), points, strict=True)},
        {edge.id: edge},
        [],
    )


@pytest.mark.parametrize("walk_cover", [False, True], ids=["road", "walk"])
def test_lowest_cover_at_roof_edge_preserves_headroom_and_ramp(walk_cover):
    # The surface misses the centreline and reaches its lowest height well outside the roof.
    cover = [(-10.0, 63.0, 9.25), (30.0, 67.0, 9.25)]
    graph = _road(cover) if not walk_cover else RoadGraph({}, {}, [])
    tunnel = PedestrianWay(
        "passage",
        [(0.0, 65.0, 0.0), (20.0, 65.0, 0.0)],
        "footway",
        2,
        None,
        covered=True,
        layer=-1,
        width_m=2.0,
    )
    approach = PedestrianWay(
        "approach",
        [(-40.0, 65.0, 0.0), (0.0, 65.0, 0.0)],
        "footway",
        3,
        None,
    )
    graph.pedestrian = [tunnel, approach]
    if walk_cover:
        graph.pedestrian.append(PedestrianWay("walk", cover, "footway", 4, None, width_m=2.0))

    assert dig_underpasses(graph, lambda x, z: 66.6)["tunnels"] == 1
    top = tunnel.top[0]
    floor = tunnel.polyline[0][1]
    # The slope reaches 64 m at the start of the roof. The low end 10 m away is irrelevant.
    assert top == pytest.approx(64.0 - ROOF_GAP_M, abs=0.01)
    assert tunnel.top[-1] == top
    assert tunnel.polyline[-1][1] == floor
    assert top - floor == pytest.approx(CLEARANCE_M - CEILING_SLAB_M)
    assert approach.polyline[-1][1] == pytest.approx(floor)
    assert approach.polyline[0][1] == 65.0
    for a, b in zip(approach.polyline, approach.polyline[1:], strict=False):
        assert abs(a[1] - b[1]) <= RAMP_GRADE * abs(a[0] - b[0]) + 1e-9


def test_mitred_corner_is_covered_with_a_lower_road_beneath_it():
    graph = _road([(26.0, 65.0, -7.0), (30.0, 65.0, -7.0)])
    below = _road([(23.0, 57.0, -5.0), (30.0, 57.0, -5.0)], layer=-2).edges["road"]
    below.id = "below"
    graph.edges[below.id] = below
    tunnel = PedestrianWay(
        "passage",
        [(0.0, 65.0, 0.0), (20.0, 65.0, 0.0), (20.0, 65.0, 20.0)],
        "footway",
        2,
        None,
        covered=True,
        layer=-1,
        width_m=2.0,
    )
    approach = PedestrianWay(
        "approach",
        [(-40.0, 65.0, 0.0), (0.0, 65.0, 0.0)],
        "footway",
        3,
        None,
    )
    graph.pedestrian = [tunnel, approach]

    dig_underpasses(graph, lambda x, z: 67.0)
    assert tunnel.top == pytest.approx([65.0 - ROOF_GAP_M] * 3)


def test_road_crossing_the_original_floor_caps_the_entire_overlap():
    road = _road([(-10.0, 60.0, 9.25), (30.0, 68.0, 9.25)], layer=-2)
    tunnel = _way("passage", [(0.0, 65.0, 0.0), (20.0, 65.0, 0.0)], covered=True)
    tunnel.layer = -1
    approach = _way("approach", [(-40.0, 65.0, 0.0), (0.0, 65.0, 0.0)])
    road.pedestrian = [tunnel, approach]

    dig_underpasses(road, lambda x, z: 67.0)
    # The road straddles the old floor at 63.6 m. Its low end within the roof still wins.
    assert tunnel.top[0] == pytest.approx(62.0 - ROOF_GAP_M, abs=0.011)
    assert tunnel.top[0] - tunnel.polyline[0][1] == pytest.approx(CLEARANCE_M - CEILING_SLAB_M)


@pytest.mark.parametrize(
    ("centre", "lowest_cover"),
    [
        ((10.0, 68.0, 8.75), 63.99),
        ((10.0, 63.5, 8.75), 62.0 + 1.5 * (10.0 - FOOTPRINT_PAD_M) / 20.0),
        ((10.0, 60.0, 7.0), 63.99),
    ],
    ids=["polygon-limits-roof", "fan-limits-roof", "centre-outside-outline"],
)
def test_junction_cover_uses_pavement_inside_roof(monkeypatch, centre, lowest_cover):
    junction = JunctionSurface(
        "junction",
        centre,
        [(-10.0, 8.25), (30.0, 8.25), (30.0, 12.25), (-10.0, 12.25)],
        [62.0, 70.0, 70.0, 62.0],
    )
    monkeypatch.setattr("osm_import.underpasses.build_junctions", lambda graph: {"j": junction})
    tunnel = _way("passage", [(0.0, 65.0, 0.0), (20.0, 65.0, 0.0)], covered=True)
    approach = _way("approach", [(-40.0, 65.0, 0.0), (0.0, 65.0, 0.0)])
    graph = _graph([tunnel, approach])

    assert dig_underpasses(graph, lambda x, z: 66.6)["tunnels"] == 1

    # The corners at 62 m are below the initial floor and outside the roof footprint.
    # A low centre puts the minimum where a fan spoke enters the west roof edge.
    assert tunnel.top == pytest.approx([lowest_cover - ROOF_GAP_M] * 2)
    assert tunnel.top[0] - tunnel.polyline[0][1] == pytest.approx(CLEARANCE_M - CEILING_SLAB_M)


@pytest.mark.parametrize(
    ("road_y", "run", "kind", "floor", "reverse"),
    [(None, 10.0, "footway", 63.2, False), (65.5, 10.0, "steps", 62.3, True)],
    ids=["first-pass-ramp", "lowered-roof-steps"],
)
def test_short_approach_keeps_walk_contact_after_first_ramp(road_y, run, kind, floor, reverse):
    # The first ramp drops the far end to 64.7 m, outside the tolerance of the 65 m walk.
    tunnel = _way("passage", [(0.0, 65.0, 0.0), (20.0, 65.0, 0.0)], covered=True)
    approach = _way("approach", [(-run, 65.0, 0.0), (0.0, 65.0, 0.0)])
    walk = _way("walk", [(-40.0, 65.0, 0.0), (-run, 65.0, 0.0)])
    if reverse:
        approach.polyline.reverse()
    graph = _road([(0.0, road_y, 9.25), (20.0, road_y, 9.25)]) if road_y else _graph([])
    graph.pedestrian = [tunnel, approach, walk]

    dig_underpasses(graph, lambda x, z: 66.6)

    if reverse:
        approach.polyline.reverse()
    assert approach.kind == kind
    assert approach.polyline[0] == walk.polyline[-1]
    assert approach.polyline[-1] == tunnel.polyline[0]
    assert tunnel.polyline[0][1] == pytest.approx(floor)
    assert tunnel.top[0] == pytest.approx(floor + CLEARANCE_M - CEILING_SLAB_M)
    assert (approach.polyline[0][1] - approach.polyline[-1][1]) / run == pytest.approx(
        (65.0 - floor) / run
    )
    lift_buried_paths(graph, lambda x, z: 65.2)
    assert approach.polyline[0] == walk.polyline[-1]


@pytest.mark.parametrize(("run", "kind"), [(20.0, "footway"), (13.0, "steps")])
def test_lowered_approach_meets_its_walk_at_both_grades(run, kind):
    graph = _road([(0.0, 64.0, 9.25), (20.0, 64.0, 9.25)])
    tunnel = _way("passage", [(0.0, 65.0, 0.0), (20.0, 65.0, 0.0)], covered=True)
    approach = _way("approach", [(-run, 65.0, 0.0), (0.0, 65.0, 0.0)])
    walk = _way("walk", [(-40.0, 65.0, 0.0), (-run, 65.0, 0.0)])
    graph.pedestrian = [tunnel, approach, walk]

    dig_underpasses(graph, lambda x, z: 66.6)

    assert approach.polyline[0] == walk.polyline[-1]
    assert approach.polyline[-1] == tunnel.polyline[0]
    assert approach.kind == kind
    grade = (walk.polyline[-1][1] - tunnel.polyline[0][1]) / run
    assert (grade > 0.25) == (kind == "steps")
    assert tunnel.top[0] == pytest.approx(64.0 - ROOF_GAP_M)
    # Terrain may lift the adjoining walk away from the portal, but not at the shared point.
    assert lift_buried_paths(graph, lambda x, z: 65.2) == 1
    assert walk.polyline[0][1] > 65.0
    assert approach.polyline[0] == walk.polyline[-1]


# ---------------------------------------------------------------------------- road tunnels


def _tunnel_road(eid, pts, tunnel, width=7.0, a="a", b="b"):
    return RoadEdge(
        eid,
        a,
        b,
        list(pts),
        "service",
        1,
        1,
        False,
        30,
        width,
        -1 if tunnel else 0,
        False,
        tunnel,
        None,
        1,
        [],
    )


def _hill(top_y):
    """A ridge: top_y over |x| < 30, falling to 50 at |x| = 60."""

    def sample(x, z):
        return 50.0 + (top_y - 50.0) * max(0.0, min(1.0, (60.0 - abs(x)) / 30.0))

    return sample


def test_a_road_tunnel_under_a_hill_gets_the_tunnel_profile_and_tops():
    tunnel = _tunnel_road("t", [(-40, 50, 0), (40, 50, 0)], tunnel=True)
    g = RoadGraph({}, {"t": tunnel}, [])
    stats = dig_road_tunnels(g, _hill(62.0))
    assert stats["road_tunnels"] == 1
    assert tunnel.profile == "tunnel"
    # A vertex every ROAD_TOP_STEP_M at least, the road's own height kept.
    assert len(tunnel.polyline) >= 80 / ROAD_TOP_STEP_M + 1
    assert all(p[1] == pytest.approx(50.0) for p in tunnel.polyline)
    assert len(tunnel.top) == len(tunnel.polyline)
    mid = tunnel.top[len(tunnel.top) // 2]
    assert mid == pytest.approx(62.0 - ROOF_GAP_M)
    # At the portals the roof stands at least the headroom and slab over the road.
    assert min(tunnel.top) >= 50.0 + ROAD_HEADROOM_M + CEILING_SLAB_M - 1e-6


def test_a_road_tunnel_under_a_street_takes_the_street_as_its_cover():
    tunnel = _tunnel_road("t", [(-20, 50, 0), (20, 50, 0)], tunnel=True)
    street = _tunnel_road("s", [(0, 58, -40), (0, 58, 40)], tunnel=False, width=10.0, a="c", b="d")
    g = RoadGraph({}, {"t": tunnel, "s": street}, [])
    dig_road_tunnels(g, _hill(65.0))
    assert tunnel.profile == "tunnel"
    under = min(range(len(tunnel.polyline)), key=lambda i: abs(tunnel.polyline[i][0]))
    assert tunnel.top[under] == pytest.approx(58.0 - ROOF_GAP_M)


def test_a_shallow_road_tunnel_is_opened():
    tunnel = _tunnel_road("t", [(-40, 50, 0), (40, 50, 0)], tunnel=True)
    g = RoadGraph({}, {"t": tunnel}, [])
    stats = dig_road_tunnels(g, _hill(50.0 + ROAD_MIN_COVER_M - 0.5))
    assert stats["road_tunnels_opened"] == 1
    assert tunnel.profile == "" and tunnel.top == [] and tunnel.opened
    ground, _ = _road_footprints(g, include_pedestrian=False)
    assert ground and all(seg[7] == FLAT_MARGIN_M for seg in ground)


def test_a_road_tunnel_under_a_building_is_left_to_the_garage():
    tunnel = _tunnel_road("t", [(-10, 50, 0), (10, 50, 0)], tunnel=True)
    g = RoadGraph({}, {"t": tunnel}, [])
    footprint = Polygon([(-15, -10), (15, -10), (15, 10), (-15, 10)])
    stats = dig_road_tunnels(g, _hill(62.0), [footprint])
    assert stats["road_tunnels_under_buildings"] == 1
    assert tunnel.profile == "" and not tunnel.opened
    ground, _ = _road_footprints(g, include_pedestrian=False)
    assert ground == []


def test_a_deep_road_tunnel_is_cut_only_at_its_portals():
    tunnel = _tunnel_road("t", [(-40, 50, 0), (40, 50, 0)], tunnel=True)
    g = RoadGraph({}, {"t": tunnel}, [])
    dig_road_tunnels(g, _hill(62.0))
    cut = tunnel.cut
    assert len(cut) == len(tunnel.polyline) - 1
    assert cut[0] and cut[-1]  # the portals
    assert not cut[len(cut) // 2]  # 12 m under the hill: the ground stays over it
    # Only the cut segments flatten the ground, at the bed with no blend.
    # The strips are square-ended and stop a terrain cell short of the buried stretch, so the
    # grid's ramp up to the untouched ground stays inside the cut.
    ground, _ = _road_footprints(g, include_pedestrian=False)
    assert ground
    assert all(seg[7] == TUNNEL_MARGIN_M and seg[8] == 0.0 for seg in ground)
    assert {seg[9] for seg in ground} <= {SQUARE, SQUARE_A, SQUARE_B, ROUND}
    first_buried = tunnel.polyline[cut.index(False)][0]
    last_buried = tunnel.polyline[len(cut) - cut[::-1].index(False)][0]
    for seg in ground:
        for x in (seg[0], seg[2]):
            assert (
                x <= first_buried - TERRAIN_RES_M + 1e-6 or x >= last_buried + TERRAIN_RES_M - 1e-6
            )


@pytest.mark.parametrize("shift", [0.0, 1.0, 2.0, 3.0])  # against the terrain grid
def test_the_ground_stays_up_over_the_buried_stretch_beside_a_long_cut(shift):
    # The round joints inside a cut run reached past its square ends and pulled the ground down
    # over the buried stretch: it hung into the passage, low enough to stop a truck.
    tunnel = _tunnel_road("t", [(20 + shift, 50, 128), (236 + shift, 50, 128)], tunnel=True)
    g = RoadGraph({}, {"t": tunnel}, [])

    def dip(x, z):  # thin cover over a long middle stretch, thick on both sides
        return 50.0 + ROAD_HEADROOM_M + 0.5 if abs(x - 128.0) < 30.0 else 62.0

    dig_road_tunnels(g, dip)
    ground, _ = _road_footprints(g, include_pedestrian=False)
    n = SAMPLES_PER_CHUNK
    chunk = ChunkTerrain(0, 0, np.zeros((n, n), dtype=np.float32))
    dist, _y, half, _sh = _distance_field(chunk, ground, 20.0)
    row = int((128.0 - chunk.min_z) / TERRAIN_RES_M)
    lowered = dist[row] <= half[row]
    xs = [chunk.min_x + c * TERRAIN_RES_M for c in range(n)]
    pairs = zip(tunnel.polyline, tunnel.polyline[1:], tunnel.cut, strict=False)
    buried = [(a[0], b[0]) for a, b, cut in pairs if not cut]
    assert buried and lowered.any()
    # The grid slopes for a whole cell beside a lowered one, so neither may touch the stretch.
    for x, low in zip(xs, lowered, strict=True):
        if low:
            assert not any(a < x + TERRAIN_RES_M and b > x - TERRAIN_RES_M for a, b in buried), x


def test_a_thin_stretch_of_cover_is_cut_open():
    tunnel = _tunnel_road("t", [(-40, 50, 0), (40, 50, 0)], tunnel=True)
    g = RoadGraph({}, {"t": tunnel}, [])

    def dip(x, z):  # a ridge with a hollow over the middle, thinner than the ceiling and slab
        return 50.0 + ROAD_HEADROOM_M + 0.5 if abs(x) < 6.0 else _hill(62.0)(x, z)

    dig_road_tunnels(g, dip)
    mid = min(range(len(tunnel.cut)), key=lambda i: abs(tunnel.polyline[i][0] + 2.0))
    assert tunnel.cut[mid]
    assert not all(tunnel.cut)


def test_a_parking_aisle_tunnel_is_left_to_the_garage_builder():
    aisle = _tunnel_road("t", [(-40, 50, 0), (40, 50, 0)], tunnel=True)
    aisle.road_class = "parking"
    g = RoadGraph({}, {"t": aisle}, [])
    stats = dig_road_tunnels(g, _hill(62.0))
    assert aisle.profile == "" and not aisle.opened
    assert stats["road_tunnels_parking"] == 1


def test_overlapping_buildings_count_once_over_a_tunnel():
    tunnel = _tunnel_road("t", [(-50, 50, 0), (50, 50, 0)], tunnel=True)
    g = RoadGraph({}, {"t": tunnel}, [])
    # Two copies of one footprint over 30 m of the 100 m tunnel: 30 %, not 60 %.
    box = Polygon([(-15, -10), (15, -10), (15, 10), (-15, 10)])
    stats = dig_road_tunnels(g, _hill(62.0), [box, box])
    assert stats["road_tunnels_under_buildings"] == 0
    assert tunnel.profile == "tunnel"


def test_a_bend_inside_a_cut_flattens_its_outside_corner():
    """A width-7 tunnel bending 90 degrees, all of it cut (thin cover): the terrain at the
    outside of the bend, inside the mitered passage, is at the bed too."""
    tunnel = _tunnel_road("t", [(20, 50, 20), (40, 50, 20), (40, 50, 40)], tunnel=True)
    g = RoadGraph({}, {"t": tunnel}, [])
    dig_road_tunnels(g, lambda x, z: 55.5)
    assert all(tunnel.cut)
    ground, _ = _road_footprints(g, include_pedestrian=False)
    # The outside corner of the bend, inside the passage: some strip reaches it.
    corner = (42.0, 18.0)

    def reaches(seg):
        ax, az, bx, bz, _ay, _by, hw, margin = seg[:8]
        dx, dz = bx - ax, bz - az
        t = max(
            0.0, min(1.0, ((corner[0] - ax) * dx + (corner[1] - az) * dz) / (dx * dx + dz * dz))
        )
        square_a = seg[9] in (SQUARE, SQUARE_A)
        square_b = seg[9] in (SQUARE, SQUARE_B)
        raw = ((corner[0] - ax) * dx + (corner[1] - az) * dz) / (dx * dx + dz * dz)
        if (raw < 0 and square_a) or (raw > 1 and square_b):
            return False
        return math.hypot(corner[0] - (ax + t * dx), corner[1] - (az + t * dz)) <= hw + margin

    assert any(reaches(seg) for seg in ground)
