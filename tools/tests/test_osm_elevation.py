import math

import pytest

from osm_import.cluster import cluster_junctions
from osm_import.config import load_config
from osm_import.elevation import (
    RAIL_CLEARANCE_M,
    FlatSource,
    GridSource,
    SyntheticSource,
    apply_elevation,
)
from osm_import.filter import filter_ways
from osm_import.graph import build_graph
from osm_import.projection import Projector
from tests.osm_helpers import BBOX, make_data

CFG = load_config()


def build(ways, source):
    data = make_data(ways)
    fr = filter_ways(data, CFG)
    g = build_graph(data, fr.drivable, fr.pedestrian, Projector.for_bbox(BBOX), CFG)
    cluster_junctions(g, CFG)
    return g, apply_elevation(g, source, CFG)


def grades(edge):
    pts = edge.polyline
    return [
        abs(pts[i + 1][1] - pts[i][1]) / math.dist(pts[i][::2], pts[i + 1][::2])
        for i in range(len(pts) - 1)
    ]


OVERPASS = [
    (1, [(-400, 0), (-30, 0)], {"highway": "secondary", "name": "West approach"}),
    (
        2,
        [(-30, 0), (30, 0)],
        {"highway": "secondary", "bridge": "yes", "layer": "1", "name": "Deck"},
    ),
    (3, [(30, 0), (400, 0)], {"highway": "secondary", "name": "East approach"}),
    (4, [(0, -300), (0, 300)], {"highway": "residential", "name": "Below"}),
]


def test_flat_terrain_gives_zero_heights():
    g, stats = build([(1, [(0, 0), (100, 0), (200, 0)], {"highway": "residential"})], FlatSource())
    assert stats.fixed_vertices == 0
    assert all(p[1] == 0.0 for e in g.edges.values() for p in e.polyline)


def test_bridge_on_flat_ground_rises_by_clearance_and_approaches_ramp():
    g, stats = build(OVERPASS, FlatSource(10.0))
    deck = g.edges["w2.0"]
    assert all(
        p[1] == pytest.approx(10.0 + CFG.bridge_clearance_m, abs=1e-6) for p in deck.polyline
    )
    below = g.edges["w4.0"]
    assert all(p[1] == pytest.approx(10.0) for p in below.polyline)  # does not touch the bridge
    limit = CFG.for_class("secondary").max_grade
    for eid in ("w1.0", "w3.0"):
        e = g.edges[eid]
        assert max(grades(e)) <= limit + 1e-6
        far_end = e.polyline[0] if eid == "w1.0" else e.polyline[-1]
        assert far_end[1] == pytest.approx(10.0)  # 370 m is enough to return to ground
    assert stats.bound_conflicts == 0 and stats.edges_over_grade == []


@pytest.mark.parametrize("anchored", [True, False])
@pytest.mark.parametrize(
    ("source", "track"),
    [
        (FlatSource(10.0), 10.0),
        # A hill between the deck's two ends: neither end's ground shows the track's height.
        (SyntheticSource(base=0.0, slope_x=0.0, hill_height=5.0, hill_radius=15.0), 5.0),
    ],
)
def test_a_bridge_clears_a_surface_railway(source, track, anchored):
    data = make_data(OVERPASS[:3] if anchored else OVERPASS[1:2])
    fr = filter_ways(data, CFG)
    g = build_graph(data, fr.drivable, fr.pedestrian, Projector.for_bbox(BBOX), CFG)
    g.railways = [[(0.0, -300.0), (0.0, 300.0)]]
    apply_elevation(g, source, CFG)
    deck = g.edges["w2.0"].polyline
    at = next(i for i in range(len(deck) - 1) if deck[i][0] <= 0.0 <= deck[i + 1][0])
    assert min(deck[at][1], deck[at + 1][1]) >= track + RAIL_CLEARANCE_M - 0.05


def test_bridge_over_a_trench_stays_level_with_its_abutments():
    class Trench:
        def sample(self, x, z):
            return 20.0 if abs(x) < 15 else 30.0  # 10 m deep trench under the deck

        def describe(self):
            return {"kind": "trench"}

    g, stats = build(OVERPASS, Trench())
    deck = g.edges["w2.0"]
    assert all(p[1] == pytest.approx(30.0) for p in deck.polyline)
    assert stats.vertices_clamped == 0


def test_tunnel_sinks_below_ground():
    ways = [
        (1, [(-400, 0), (-30, 0)], {"highway": "primary"}),
        (2, [(-30, 0), (30, 0)], {"highway": "primary", "tunnel": "yes", "layer": "-1"}),
        (3, [(30, 0), (400, 0)], {"highway": "primary"}),
    ]
    g, _ = build(ways, FlatSource(50.0))
    tunnel = g.edges["w2.0"]
    assert all(p[1] == pytest.approx(50.0 - CFG.bridge_clearance_m) for p in tunnel.polyline)


def test_steep_natural_slope_is_limited_to_class_grade():
    class Cliff:
        def sample(self, x, z):
            return 0.0 if x < 0 else 30.0

        def describe(self):
            return {"kind": "cliff"}

    ways = [(1, [(-300, 0), (-10, 0), (10, 0), (300, 0)], {"highway": "residential"})]
    g, stats = build(ways, Cliff())
    e = g.edges["w1.0"]
    assert max(grades(e)) <= CFG.for_class("residential").max_grade + 1e-3
    assert stats.edges_over_grade == []


def test_grid_source_bilinear():
    import numpy as np

    heights = np.array([[0.0, 10.0], [20.0, 30.0]], dtype=np.float32)
    src = GridSource(heights, min_x=0.0, min_z=0.0, res=10.0)
    assert src.sample(0, 0) == pytest.approx(0.0)
    assert src.sample(5, 0) == pytest.approx(5.0)
    assert src.sample(0, 5) == pytest.approx(10.0)
    assert src.sample(5, 5) == pytest.approx(15.0)
    assert src.sample(-100, -100) == pytest.approx(0.0)  # clamped to the grid


def test_shared_node_is_continuous_across_edges():
    ways = [
        (1, [(-200, 0), (0, 0), (200, 0)], {"highway": "secondary"}),
        (2, [(0, -200), (0, 0), (0, 200)], {"highway": "residential"}),
    ]
    g, _ = build(ways, SyntheticSource())
    centre = g.nodes["n1001"].position[1]
    for e in g.edges.values():
        for nid, p in ((e.from_node, e.polyline[0]), (e.to_node, e.polyline[-1])):
            if nid == "n1001":
                assert p[1] == centre
    assert centre == pytest.approx(SyntheticSource().sample(0, 0), abs=0.5)


def test_elevation_is_deterministic():
    g1, _ = build(OVERPASS, SyntheticSource())
    g2, _ = build(OVERPASS, SyntheticSource())
    for eid in g1.edges:
        assert g1.edges[eid].polyline == g2.edges[eid].polyline


def test_path_under_a_bridge_is_cut_but_deck_sidewalk_kept():
    from osm_import.elevation import split_pedestrian_under_bridges
    from osm_import.graph import PedestrianWay

    g, _ = build(
        [
            (1, [(-100, 0), (-30, 0)], {"highway": "primary"}),
            (
                2,
                [(-30, 0), (30, 0)],
                {"highway": "primary", "bridge": "yes", "layer": "1", "width": "10"},
            ),
            (3, [(30, 0), (100, 0)], {"highway": "primary"}),
        ],
        FlatSource(10.0),
    )
    path = PedestrianWay(
        "p1",
        [(0.0, 4.0, -40.0), (0.0, 4.0, -3.0), (0.0, 4.0, 3.0), (0.0, 4.0, 40.0)],
        "footway",
        1,
        None,
        "path",
        1.5,
    )
    deck_walk = PedestrianWay(
        "p2", [(-30.0, 16.1, 4.5), (30.0, 16.1, 4.5)], "footway", 2, None, "sidewalk", 2.0
    )
    g.pedestrian = [path, deck_walk]
    assert split_pedestrian_under_bridges(g) == 1
    ids = sorted(w.id for w in g.pedestrian)
    assert ids == ["p2"]  # the path had no piece with two vertices left outside the deck


def test_cycleway_across_a_street_is_flush_with_it_and_ramps_at_the_curb():
    from osm_import.elevation import apply_pedestrian_elevation
    from osm_import.graph import PedestrianWay

    g, _ = build(
        [(1, [(-100, 0), (100, 0)], {"highway": "residential", "width": "8"})], FlatSource(10.0)
    )
    track = PedestrianWay(
        "p1", [(0.0, 0.0, -20.0), (0.0, 0.0, 20.0)], "cycleway", 1, None, "cycleway", 2.0
    )
    g.pedestrian = [track]
    apply_pedestrian_elevation(g, FlatSource(10.0), CFG)
    pts = track.polyline
    curb = float(CFG.pedestrian.get("curb_height_m", 0.12))
    # terrain, curb ramp, flush, flush, curb ramp, terrain: the step sits at the road edge.
    ys = [round(p[1], 3) for p in pts]
    assert ys == [10.0, round(10.0 + curb, 3), 10.02, 10.02, round(10.0 + curb, 3), 10.0], pts
    zs = [p[2] for p in pts]
    assert zs == sorted(zs)
    assert 0.3 < zs[2] - zs[1] < 0.5 and 0.3 < zs[4] - zs[3] < 0.5, zs
    assert pts[0][2] == -20.0 and pts[-1][2] == 20.0


@pytest.fixture
def sidewalk_at_a_bank():
    ways = [
        (1, [(-50, 0), (50, 0)], {"highway": "secondary", "width": "8"}),
        (2, [(0, 9), (12, 6)], {"highway": "footway", "footway": "sidewalk"}),
        (3, [(-12, 5), (-3, 5), (0, 9)], {"highway": "cycleway"}),
        (4, [(0, 9), (0, 19), (0, 40)], {"highway": "path"}),
        (5, [(0, 19), (0, 40)], {"highway": "footway"}),
        (6, [(0, 9), (7, 14)], {"highway": "steps"}),
        (7, [(0, 9), (-7, 14)], {"highway": "path", "layer": "1"}),
        (8, [(0, 9), (7, 16)], {"highway": "path", "covered": "yes"}),
    ]

    class Bank:
        def sample(self, x: float, z: float) -> float:
            return 10.0 if z < 6 else 15.0

    return ways, Bank()


@pytest.mark.parametrize("reverse", [False, True])
def test_cycleway_and_paths_meet_the_sidewalk_below_a_bank(sidewalk_at_a_bank, reverse):
    from osm_import.elevation import apply_pedestrian_elevation

    ways, terrain = sidewalk_at_a_bank
    graph, _ = build(ways, FlatSource(10.0))
    walks = {w.osm_way_id: w for w in graph.pedestrian}
    if reverse:
        graph.pedestrian.reverse()
        for w in graph.pedestrian:
            w.polyline.reverse()
    apply_pedestrian_elevation(graph, terrain, CFG)
    if reverse:
        for w in graph.pedestrian:
            w.polyline.reverse()

    sidewalk, cycleway, path, branch = (walks[i] for i in (2, 3, 4, 5))
    assert cycleway.polyline[-1] == path.polyline[0] == sidewalk.polyline[0]
    assert sidewalk.polyline[0][1] == pytest.approx(10.12)
    assert path.polyline[1] == branch.polyline[0]
    assert path.polyline[1][1] < 15.0
    assert path.polyline[-1][1] == 15.0
    for walk in (cycleway, path, branch):
        assert max(grades(walk)) <= 0.25 + 1e-6
    for way_id in (6, 7, 8):
        assert walks[way_id].polyline[0][1] == 15.0


def test_terrain_only_path_seeds_the_join_at_the_sidewalk(sidewalk_at_a_bank):
    from osm_import.elevation import apply_pedestrian_elevation

    ways, terrain = sidewalk_at_a_bank
    graph, _ = build([way for way in ways if way[0] != 3], FlatSource(10.0))
    apply_pedestrian_elevation(graph, terrain, CFG)
    walks = {way.osm_way_id: way for way in graph.pedestrian}
    sidewalk, path, branch = (walks[i] for i in (2, 4, 5))
    assert path.polyline[0] == sidewalk.polyline[0]
    assert path.polyline[0][1] == pytest.approx(10.12)
    assert path.polyline[1] == branch.polyline[0]
    assert path.polyline[1][1] < 15.0
    assert path.polyline[-1][1] == 15.0
    for walk in (path, branch):
        assert max(grades(walk)) <= 0.25 + 1e-6
    for way_id in (6, 7, 8):
        assert walks[way_id].polyline[0][1] == 15.0


def test_short_sidewalk_join_uses_steps_and_keeps_both_contacts():
    from osm_import.elevation import _join_paths_to_sidewalks
    from osm_import.graph import PedestrianWay

    path = PedestrianWay(
        "p1", [(0.0, 15.0, 9.0), (0.0, 15.0, 19.0), (0.0, 15.12, 22.0)], "path", 1, None
    )
    terrain = {(0.0, 9.0): 15.0, (0.0, 19.0): 15.0}
    sidewalk_y = 10.12
    max_grade = 0.25
    sidewalk = {(0.0, 9.0): sidewalk_y}
    _join_paths_to_sidewalks([path], terrain, sidewalk, max_grade, 1.5, finalize=False)
    assert path.kind == "footway"
    assert max(grades(path)) == pytest.approx(max_grade)

    contacts = _join_paths_to_sidewalks([path], terrain, sidewalk, max_grade, 1.5)

    assert path.polyline[0][1] == sidewalk_y
    assert path.polyline[-1][1] == 15.12
    assert contacts == {path.polyline[0]}
    assert path.kind == path.road_class == "steps"
    assert path.profile == "trench"
    assert grades(path) == pytest.approx([0.425, max_grade])


def test_lower_building_passage_follows_shared_sidewalk_portals():
    from osm_import.elevation import apply_pedestrian_elevation

    sidewalk = {"highway": "footway", "footway": "sidewalk"}
    passage = {**sidewalk, "tunnel": "building_passage", "layer": "-1"}
    graph, _ = build(
        [
            (1, [(-50, 0), (50, 0)], {"highway": "secondary", "width": "8"}),
            (2, [(-20, 5), (-12, 5)], sidewalk),
            (3, [(-12, 5), (-4, 6), (12, 5)], passage),
            (4, [(12, 5), (20, 5)], sidewalk),
            (5, [(12, 5), (12, 14)], passage),
        ],
        SyntheticSource(base=10.0, slope_x=0.05, hill_height=0.0),
    )
    apply_pedestrian_elevation(graph, FlatSource(16.0), CFG)

    left, lower, right, unanchored = graph.pedestrian
    start, mid, end = lower.polyline
    assert start == left.polyline[-1]
    assert end == right.polyline[0]
    assert start[1] < mid[1] < end[1] < 16.0
    assert max(grades(lower)) == pytest.approx(min(grades(lower)))
    assert lower.profile == "trench"
    assert unanchored.polyline[-1][1] == 16.0


def test_sidewalks_follow_roads_on_their_own_layer():
    """Issue #14: a bridge's sidewalk crossing right above the street below took that street's
    height and lay across it; a street's sidewalk passing under a bridge must not ride the deck."""
    from osm_import.elevation import apply_pedestrian_elevation
    from osm_import.graph import PedestrianWay

    g, _ = build(OVERPASS, FlatSource(10.0))
    deck = next(e for e in g.edges.values() if e.bridge)
    below = next(e for e in g.edges.values() if e.name == "Below")
    deck_y = max(p[1] for p in deck.polyline)
    below_y = min(p[1] for p in below.polyline)
    assert deck_y - below_y > 4.0  # the deck clears the street
    hw = deck.width_m / 2.0
    on_deck = PedestrianWay(
        "p1",
        [(-25.0, 0.0, hw + 1.0), (0.0, 0.0, hw + 1.0), (25.0, 0.0, hw + 1.0)],
        "footway",
        1,
        None,
        "sidewalk",
        2.0,
        layer=1,
    )
    at_street = PedestrianWay(
        "p2",
        [(6.0, 0.0, -40.0), (6.0, 0.0, 0.0), (6.0, 0.0, 40.0)],
        "footway",
        2,
        None,
        "sidewalk",
        2.0,
    )
    g.pedestrian = [on_deck, at_street]
    apply_pedestrian_elevation(g, FlatSource(10.0), CFG)
    over_street = min(on_deck.polyline, key=lambda p: abs(p[0]))
    assert over_street[1] > deck_y - 0.5, on_deck.polyline
    under_deck = min(at_street.polyline, key=lambda p: abs(p[2]))
    assert under_deck[1] < below_y + 1.0, at_street.polyline


def test_a_sidewalk_does_not_climb_onto_a_road_overhead_on_its_own_layer():
    """The 417 over Metcalfe: the motorway's approach segments are layer 0 like the street, but
    6 m above it, and nearer to the sidewalk under them than the street is. The sidewalk keeps
    to the street's level rather than jumping up to theirs."""
    from osm_import.elevation import apply_pedestrian_elevation
    from osm_import.graph import PedestrianWay

    g, _ = build(
        [
            (1, [(0, -300), (0, 300)], {"highway": "secondary", "name": "Street"}),
            (2, [(-300, 0), (300, 0)], {"highway": "motorway", "name": "Overhead"}),
        ],
        FlatSource(10.0),
    )
    over = [e for e in g.edges.values() if e.name == "Overhead"]
    for e in over:
        e.polyline = [(x, 16.0, z) for x, _y, z in e.polyline]
    walk = PedestrianWay(
        "p1", [(7.0, 0.0, float(z)) for z in range(-40, 41, 5)], "footway", 1, None, "sidewalk", 2.0
    )
    g.pedestrian = [walk]
    apply_pedestrian_elevation(g, FlatSource(10.0), CFG)
    ys = [p[1] for p in walk.polyline]
    assert max(ys) < 11.0, walk.polyline


def test_bridge_tag_puts_a_pedestrian_way_on_layer_one():
    g, _ = build(
        [
            (1, [(-100, 0), (100, 0)], {"highway": "residential"}),
            (
                2,
                [(-50, 5), (50, 5)],
                {"highway": "footway", "footway": "sidewalk", "bridge": "yes"},
            ),
            (3, [(-50, -5), (50, -5)], {"highway": "footway", "footway": "sidewalk"}),
            (4, [(-50, 9), (50, 9)], {"highway": "footway", "bridge": "yes", "layer": "2"}),
        ],
        FlatSource(10.0),
    )
    layers = {w.osm_way_id: w.layer for w in g.pedestrian}
    assert layers == {2: 1, 3: 0, 4: 2}


def test_surface_sidewalk_without_a_same_layer_road_uses_ground():
    from osm_import.elevation import apply_pedestrian_elevation
    from osm_import.graph import PedestrianWay

    g, _ = build(
        [(1, [(-100, 0), (100, 0)], {"highway": "service", "layer": "-1", "width": "8"})],
        FlatSource(10.0),
    )
    for e in g.edges.values():
        e.polyline = [(x, 2.0, z) for x, _y, z in e.polyline]
    # A fully transverse way used to hit the cross-direction fallback and be split at
    # the underground road's edges as well as inherit its height.
    walk = PedestrianWay("p1", [(0.0, 0.0, -8.0), (0.0, 0.0, 8.0)], "footway", 1, None, "sidewalk")
    g.pedestrian = [walk]
    apply_pedestrian_elevation(g, FlatSource(10.0), CFG)
    assert walk.polyline == [(0.0, 10.0, -8.0), (0.0, 10.0, 8.0)]


def test_sidewalk_prefers_street_to_lower_driveway_on_nominal_surface_layer():
    from osm_import.elevation import apply_pedestrian_elevation
    from osm_import.graph import PedestrianWay

    g, _ = build(
        [
            (1, [(-100, 0), (100, 0)], {"highway": "residential", "width": "10"}),
            (2, [(-100, 8), (100, 8)], {"highway": "service", "service": "driveway"}),
        ],
        FlatSource(10.0),
    )
    driveway = g.edges["w2.0"]
    assert driveway.road_class == "parking"
    driveway.polyline = [(x, 2.0, z) for x, _y, z in driveway.polyline]
    walk = PedestrianWay(
        "p1", [(-10.0, 0.0, 7.5), (10.0, 0.0, 7.5)], "footway", 1, None, "sidewalk"
    )
    g.pedestrian = [walk]
    apply_pedestrian_elevation(g, FlatSource(10.0), CFG)
    curb = float(CFG.pedestrian.get("curb_height_m", 0.12))
    assert all(y == pytest.approx(10.0 + curb) for _, y, _ in walk.polyline)
