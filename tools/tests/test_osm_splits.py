"""A two-way road dividing into one-way carriageways (update-junction-surfaces, #78)."""

import math
import re
from itertools import pairwise
from pathlib import Path

from osm_import.config import load_config
from osm_import.forks import shape_splits
from osm_import.graph import RoadEdge, RoadGraph, RoadNode


def _edge(eid, a, b, pts, oneway, width):
    return RoadEdge(
        eid,
        a,
        b,
        pts,
        "secondary",
        1,
        0 if oneway else 1,
        oneway,
        50,
        width,
        0,
        False,
        False,
        "Colonel By Drive",
        1,
        [],
    )


def _split(angle_deg=4.3, leave_on_right=True, arrive_oneway=True):
    """A two-way road from the west ends at c; two carriageways leave east, `angle_deg` either
    side of due east, both drawn from c. The carriageway carrying traffic away from c is drawn
    on the right of east (+z) unless `leave_on_right` is False."""
    t = math.radians(angle_deg)
    right = (100 * math.cos(t), 0.0, 100 * math.sin(t))
    left = (100 * math.cos(t), 0.0, -100 * math.sin(t))
    leave_to, arrive_from = (right, left) if leave_on_right else (left, right)
    nodes = {
        "w": RoadNode("w", (-100.0, 0.0, 0.0), [1]),
        "c": RoadNode("c", (0.0, 0.0, 0.0), [2]),
        "l": RoadNode("l", leave_to, [3]),
        "r": RoadNode("r", arrive_from, [4]),
    }
    edges = {
        "two": _edge("two", "w", "c", [(-100.0, 0.0, 0.0), (0.0, 0.0, 0.0)], False, 7.0),
        "leave": _edge("leave", "c", "l", [(0.0, 0.0, 0.0), leave_to], True, 3.5),
        "arrive": _edge("arrive", "r", "c", [arrive_from, (0.0, 0.0, 0.0)], arrive_oneway, 3.5),
    }
    return RoadGraph(nodes, edges, [])


def test_the_carriageways_start_on_their_own_side_of_the_two_way_road():
    g = _split()
    stats = shape_splits(g, load_config())
    assert stats.splits == 1
    start = g.edges["leave"].polyline[0]
    end = g.edges["arrive"].polyline[-1]
    # Traffic leaving keeps right (+z when heading east); each outer edge meets the two-way's.
    assert math.isclose(start[2], 1.75, abs_tol=0.02)
    assert math.isclose(end[2], -1.75, abs_tol=0.02)
    assert math.isclose(start[2] + 1.75, 3.5, abs_tol=0.02)
    # The move fades out: the far ends stay where OSM put them.
    assert g.edges["leave"].polyline[-1] == _split().edges["leave"].polyline[-1]
    assert g.edges["arrive"].polyline[0] == _split().edges["arrive"].polyline[0]


def test_a_pair_drawn_on_the_wrong_sides_is_left_alone():
    g = _split(leave_on_right=False)
    stats = shape_splits(g, load_config())
    assert stats.splits == 0
    assert stats.skipped_sides == 1
    assert g.edges["leave"].polyline[0] == (0.0, 0.0, 0.0)


def test_carriageways_that_part_quickly_are_still_a_split():
    g = _split(angle_deg=19.5)  # Cross Boulevard in the proving ground: 39 degrees between them
    assert shape_splits(g, load_config()).splits == 1


def test_a_two_way_road_meeting_two_two_way_roads_is_not_a_split():
    g = _split(arrive_oneway=False)
    assert shape_splits(g, load_config()).splits == 0
    assert g.edges["leave"].polyline[0] == (0.0, 0.0, 0.0)


def test_carriageways_leaving_too_far_apart_are_not_a_split():
    g = _split(angle_deg=30.0)  # 60 degrees between them: a fork in the road, not one dividing
    assert shape_splits(g, load_config()).splits == 0


def _highway_end(speed=100, length=200.0):
    """A highway of two lanes each way, 12 m apart, drawn to one point where it becomes a street."""
    g = _split()
    out = [(0.0, 0.0, 0.0), (60.0, 0.0, 6.0), (length, 0.0, 6.0)]
    back = [(length, 0.0, -6.0), (60.0, 0.0, -6.0), (0.0, 0.0, 0.0)]
    for eid, pts in (("leave", out), ("arrive", back)):
        e = g.edges[eid]
        e.polyline, e.width_m, e.lanes_forward, e.speed_kph = pts, 10.5, 2, speed
    g.nodes["l"].position, g.nodes["r"].position = out[-1], back[0]
    # Ids as the importer makes them.
    g.nodes["c"].id = "n5"
    nodes = {n.id: n for n in g.nodes.values()}
    edges = {}
    for old, new in (("two", "w3.0"), ("leave", "w1.0"), ("arrive", "w2.0")):
        e = edges[new] = g.edges[old]
        e.id = new
        e.from_node = "n5" if e.from_node == "c" else e.from_node
        e.to_node = "n5" if e.to_node == "c" else e.to_node
    return RoadGraph(nodes, edges, [])


def _overlap(g):
    """How deep the two directions' ribbons lie in each other, sampled along the highway."""
    ways = {name: [e for i, e in g.edges.items() if i.startswith(name)] for name in ("w1.", "w2.")}
    worst = -math.inf

    def edge_of(name, x):
        for e in ways[name]:
            pts = sorted(e.polyline)
            if pts[0][0] - 1e-6 <= x <= pts[-1][0] + 1e-6:
                for a, b in pairwise(pts):
                    if a[0] - 1e-6 <= x <= b[0] + 1e-6 and b[0] > a[0]:
                        z = a[2] + (b[2] - a[2]) * (x - a[0]) / (b[0] - a[0])
                        if e.width_m < 10.5:
                            return z, e.width_m / 2.0
                        length = pts[-1][0] - pts[0][0]
                        grown = min((x - pts[0][0]) / min(80.0, length / 2.0), 1.0)
                        return z, 1.75 + (5.25 - 1.75) * grown
        raise AssertionError(f"no {name} at {x}")

    for i in range(1, 199):
        (z1, h1), (z2, h2) = edge_of("w1.", float(i)), edge_of("w2.", float(i))
        worst = max(worst, h1 + h2 - (z1 - z2))
    return worst


def test_a_highway_narrows_to_one_lane_each_way_and_its_directions_never_overlap():
    g = _highway_end()
    stats = shape_splits(g, load_config())
    assert (stats.splits, stats.narrowed) == (1, 2)
    for throat, node in (("w1.1", 0), ("w2.1", -1)):
        e = g.edges[throat]
        assert (e.lanes_forward, e.lanes_backward, e.width_m) == (1, 0, 3.5)
        assert math.isclose(abs(e.polyline[node][2]), 1.75, abs_tol=0.02)
    assert _overlap(g) < 0.1
    # The pack format's own id forms.
    schema = (Path(__file__).parents[2] / "docs/pack-format/road_graph.schema.v0.json").read_text()
    assert "^[ncb][0-9]+$" in schema
    assert all(re.fullmatch(r"[ncb][0-9]+", n) for n in g.nodes if n not in "wlr")
    assert all(re.fullmatch(r"w[0-9]+\.[0-9]+(b[0-9]+)?", e) for e in g.edges)
    # Each piece joins the next, and the far ends stay where the map has them.
    assert g.edges["w1.1"].to_node == g.edges["w1.0"].from_node
    assert g.edges["w1.1"].polyline[-1] == g.edges["w1.0"].polyline[0]
    assert g.edges["w2.0"].to_node == g.edges["w2.1"].from_node
    assert g.edges["w1.0"].polyline[-1] == (200.0, 0.0, 6.0)
    assert g.edges["w2.0"].polyline[0] == (200.0, 0.0, -6.0)


def test_a_carriageway_too_short_for_a_throat_is_narrowed_whole():
    g = _highway_end()
    g.edges["w1.0"].polyline = [(0.0, 0.0, 0.0), (30.0, 0.0, 3.0)]
    shape_splits(g, load_config())
    assert g.edges["w1.0"].lanes_forward == 1
    assert "w1.1" not in g.edges


def test_the_taper_matches_the_games():
    rules = load_config().forks
    source = (Path(__file__).parents[2] / "game/world/roads/road_mesh_builder.gd").read_text()
    games = {m[1]: float(m[2]) for m in re.finditer(r"const (TAPER_\w+) := ([\d.]+)", source)}
    assert rules["taper_m"] == [games["TAPER_MIN_M"], games["TAPER_MAX_M"]]
    assert rules["taper_kph"] == [games["TAPER_SLOW_KPH"], games["TAPER_FAST_KPH"]]


def test_each_direction_takes_the_width_of_its_own_lanes():
    g = _highway_end()
    trunk = g.edges["w3.0"]  # two lanes toward the highway, one back
    trunk.width_m, trunk.lanes_forward, trunk.lanes_backward = 10.5, 2, 1
    shape_splits(g, load_config())
    leave, arrive = g.edges["w1.1"], g.edges["w2.1"]
    assert (leave.lanes_forward, leave.width_m) == (2, 7.0)
    assert (arrive.lanes_forward, arrive.width_m) == (1, 3.5)
    # Outer edges on the street's edges (5.25 m out), inner edges on its centre line.
    assert math.isclose(leave.polyline[0][2], 5.25 - 3.5, abs_tol=0.03)
    assert math.isclose(arrive.polyline[-1][2], -(5.25 - 1.75), abs_tol=0.03)


def test_a_street_with_shoulders_keeps_its_lane_widths():
    g = _highway_end()
    trunk = g.edges["w3.0"]
    trunk.width_m, trunk.lanes_forward, trunk.lanes_backward = 12.5, 2, 1
    trunk.shoulder_left_m = trunk.shoulder_right_m = 1.0
    shape_splits(g, load_config())
    for eid in ("w1.1", "w2.1"):
        e = g.edges[eid]
        assert (e.shoulder_left_m, e.shoulder_right_m) == (0.0, 1.0)
        lanes_m = e.width_m - e.shoulder_left_m - e.shoulder_right_m
        assert math.isclose(lanes_m / e.lanes_forward, 3.5, abs_tol=1e-6)


def test_narrowing_adds_no_lanes():
    g = _highway_end()
    trunk = g.edges["w3.0"]
    trunk.width_m, trunk.lanes_forward, trunk.lanes_backward = 14.0, 3, 1
    g.edges["w1.0"].width_m = 12.0  # two lanes with wide shoulders, against three
    shape_splits(g, load_config())
    assert (g.edges["w1.1"].lanes_forward, g.edges["w1.1"].width_m) == (2, 7.0)


def test_a_busway_stays_one_and_a_lost_bus_lane_is_dropped():
    g = _highway_end()
    g.edges["w1.0"].bus = "only"
    g.edges["w2.0"].bus, g.edges["w2.0"].bus_lane = "lane", 1
    shape_splits(g, load_config())
    assert g.edges["w1.1"].bus == "only"
    assert (g.edges["w2.1"].bus, g.edges["w2.1"].bus_lane) == ("", -1)
    assert (g.edges["w2.0"].bus, g.edges["w2.0"].bus_lane) == ("lane", 1)


def test_bus_stops_follow_the_piece_they_stand_on():
    g = _highway_end()
    g.bus_stops = [
        {"id": "s1", "position": (5.0, 0.0, 0.5), "edge": "w1.0"},
        {"id": "s2", "position": (90.0, 0.0, 6.0), "edge": "w1.0"},
        {"id": "s3", "position": (5.0, 0.0, -0.5), "edge": "w2.0"},
    ]
    shape_splits(g, load_config())
    assert [s["edge"] for s in g.bus_stops] == ["w1.1", "w1.0", "w2.1"]


def test_a_road_curving_on_past_the_other_ones_end_stays_put():
    g = _highway_end()
    bend = [(60.0, 0.0, 6.0)]
    for deg in range(5, 95, 5):  # a right-hand curve of 150 m radius
        t = math.radians(deg)
        bend.append((60.0 + 150.0 * math.sin(t), 0.0, 6.0 + 150.0 * (1.0 - math.cos(t))))
    g.edges["w1.0"].polyline = [(0.0, 0.0, 0.0), *bend]
    g.edges["w2.0"].polyline = [(60.0, 0.0, -6.0), (0.0, 0.0, 0.0)]
    shape_splits(g, load_config())
    assert all(p in g.edges["w1.0"].polyline for p in bend[1:])


def test_two_nodes_on_one_spot_do_not_stop_the_import():
    g = _highway_end()
    g.edges["w1.0"].polyline = [(0.0, 0.0, 0.0), (0.0, 0.0, 0.0)]
    assert shape_splits(g, load_config()).splits == 0


def test_a_crossing_soon_after_leaves_room_for_a_shorter_taper():
    near, far = _highway_end(length=70.0), _highway_end(length=70.0)
    for n in ("x", "y"):  # the far ends of one are crossings, which the game trims back to
        near.nodes[n] = RoadNode(n, (70.0, 0.0, 90.0), [9])
        end = "l" if n == "x" else "r"
        near.edges[f"w{len(near.edges) + 1}.0"] = _edge(
            f"w{len(near.edges) + 1}.0", end, n, [(70.0, 0.0, 6.0), (70.0, 0.0, 90.0)], False, 7.0
        )
        near.edges[f"w{len(near.edges) + 1}.0"] = _edge(
            f"w{len(near.edges) + 1}.0", end, n, [(70.0, 0.0, 6.0), (90.0, 0.0, 90.0)], False, 7.0
        )
    for g in (near, far):
        shape_splits(g, load_config())

    def apart(g):
        def z(e):
            return next(p[2] for p in g.edges[e].polyline if abs(p[0] - 25.0) < 6.0)

        return z("w1.0") - z("w2.0")

    assert apart(near) > apart(far) + 0.5
