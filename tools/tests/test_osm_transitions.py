"""Roads that change lanes at an intersection, and divided roads that reach one
(add-lane-transitions)."""

import math
import re

from osm_import.config import load_config
from osm_import.graph import RoadEdge, RoadGraph, RoadNode, _turn_lanes, polyline_length
from osm_import.transitions import (
    TransitionStats,
    compare,
    measure,
    shape_lane_changes,
    spread_halves,
)

CFG = load_config()


def _road(number, a, b, lanes, turns=(), nodes=None, **more):
    forward, backward = lanes
    pts = [nodes[a].position, nodes[b].position]
    edge = RoadEdge(
        f"w{number}.0",
        a,
        b,
        pts,
        more.pop("road_class", "secondary"),
        forward,
        backward,
        backward == 0,
        50,
        3.5 * (forward + backward),
        0,
        False,
        False,
        more.pop("name", f"Road {number}"),
        number,
        [],
        length_m=polyline_length(pts),
        turns_forward=list(turns),
    )
    for key, value in more.items():
        setattr(edge, key, value)
    return edge


def _crossing(west, east, turns=(), control="none", west_m=100.0):
    """A road from the west (n1) through a side street (n2) to the east (n3)."""
    at = {"n1": (-west_m, 0.0), "n2": (0.0, 0.0), "n3": (100.0, 0.0), "n4": (0.0, 100.0)}
    nodes = {n: RoadNode(n, (x, 0.0, z), [int(n[1:])]) for n, (x, z) in at.items()}
    if control != "none":
        nodes["n2"].tags["highway"] = control
    roads = [
        _road(1, "n1", "n2", west, turns, nodes),
        _road(2, "n2", "n3", east, (), nodes),
        _road(3, "n2", "n4", (1, 1), (), nodes, road_class="residential"),
    ]
    return RoadGraph(nodes, {e.id: e for e in roads}, [])


def _at_node(g, nid, way):
    return next(
        e
        for i, e in g.edges.items()
        if i.startswith(f"w{way}.") and nid in (e.from_node, e.to_node)
    )


def test_a_lane_that_ends_merges_before_the_intersection():
    g = _crossing((2, 0), (1, 0))
    assert len(measure(g, CFG)["lane_steps"]) == 1
    assert shape_lane_changes(g, CFG).cut == 1
    end = _at_node(g, "n2", 1)
    assert (end.lanes_forward, end.width_m) == (1, 3.5)
    joint = g.nodes[end.from_node]
    assert joint.junction_type == "pass_through"
    assert g.edges["w1.0"].to_node == joint.id and g.edges["w1.0"].lanes_forward == 2
    assert g.edges["w1.0"].polyline[-1] == end.polyline[0] == joint.position
    assert math.isclose(g.edges["w1.0"].length_m + end.length_m, 100.0, abs_tol=0.01)
    assert measure(g, CFG)["lane_steps"] == []


def test_an_added_lane_opens_past_the_intersection():
    g = _crossing((1, 1), (2, 2))
    shape_lane_changes(g, CFG)
    start = _at_node(g, "n2", 2)
    # Westbound: two lanes arrive and one carries on, so that one merges too.
    assert (start.lanes_forward, start.lanes_backward, start.width_m) == (1, 1, 7.0)
    assert g.edges["w2.0"].lanes_forward == 2


def test_a_turn_lane_runs_to_the_intersection():
    g = _crossing((2, 0), (1, 0), turns=("through", "right"))
    stats = shape_lane_changes(g, CFG)
    assert (stats.cut, stats.turn_lanes) == (0, 1)
    assert list(g.edges) == ["w1.0", "w2.0", "w3.0"]
    assert measure(g, CFG)["lane_steps"] == []


def test_only_the_lanes_that_turn_are_kept():
    g = _crossing((3, 0), (1, 0), turns=("through", "through", "right"))
    shape_lane_changes(g, CFG)
    assert _at_node(g, "n2", 1).lanes_forward == 2  # one straight on, one to turn


def test_an_untagged_extra_lane_at_traffic_lights_is_a_turn_lane():
    g = _crossing((2, 0), (1, 0), control="traffic_signals")
    assert shape_lane_changes(g, CFG).cut == 0


def _branch(at, lanes, arrives=False):
    """The crossing's side street replaced by a one-way branch at a shallow angle, east of it."""
    g = _crossing(*lanes)
    g.nodes["n4"].position = at
    ends = ("n4", "n2") if arrives else ("n2", "n4")
    g.edges["w3.0"] = _road(3, *ends, (1, 0), (), g.nodes)
    return g


def test_lanes_that_part_onto_a_branch_are_kept():
    g = _branch((90.0, 0.0, 60.0), ((2, 0), (1, 0)))
    assert shape_lane_changes(g, CFG).cut == 0
    g = _branch((90.0, 0.0, 60.0), ((3, 0), (1, 0)))
    shape_lane_changes(g, CFG)
    assert _at_node(g, "n2", 1).lanes_forward == 2  # one straight on, one for the branch


def test_lanes_that_join_from_a_branch_are_kept():
    g = _branch((-90.0, 0.0, 60.0), ((1, 0), (2, 0)), arrives=True)
    assert shape_lane_changes(g, CFG).cut == 0


def test_a_road_too_short_to_narrow_in_is_left_and_reported():
    g = _crossing((2, 0), (1, 0), west_m=20.0)
    stats = shape_lane_changes(g, CFG)
    assert (stats.cut, stats.too_short) == (0, 1)
    assert len(measure(g, CFG)["lane_steps"]) == 1


def test_equal_lanes_and_parking_aisles_are_left_alone():
    assert shape_lane_changes(_crossing((2, 1), (2, 1)), CFG) == TransitionStats()
    g = _crossing((2, 0), (1, 0))
    g.edges["w2.0"].road_class = "parking"
    assert shape_lane_changes(g, CFG) == TransitionStats()


def test_the_new_ids_fit_the_pack_format_and_never_collide():
    g = _crossing((3, 3), (1, 1))
    g.nodes["n5"] = RoadNode("n5", (0.0, 0.0, -100.0), [5])
    g.edges["w3.0"] = _road(3, "n4", "n2", (2, 2), (), g.nodes)
    g.edges["w4.0"] = _road(4, "n2", "n5", (1, 1), (), g.nodes)
    assert shape_lane_changes(g, CFG).cut == 2
    assert len(g.nodes) == 7 and len(g.edges) == 6
    assert all(re.fullmatch(r"[ncb][0-9]+", n) for n in g.nodes)
    assert all(re.fullmatch(r"w[0-9]+\.[0-9]+(b[0-9]+)?", e) for e in g.edges)


def _divided(gap=8.0):
    """Two one-way halves drawn from one point of a crossing of four roads, `gap` apart beyond."""
    at = {
        "n1": (-100, 0),
        "n2": (0, 0),
        "n3": (100, 0),
        "n5": (100, gap / 2),
        "n6": (100, -gap / 2),
    }
    at["n4"], at["n7"] = (0, 100), (0, -100)
    nodes = {n: RoadNode(n, (float(x), 0.0, float(z)), [int(n[1:])]) for n, (x, z) in at.items()}
    del nodes["n3"]
    roads = [
        _road(1, "n1", "n2", (2, 2), (), nodes),
        _road(2, "n2", "n5", (2, 0), (), nodes, name="Parkway"),
        _road(3, "n6", "n2", (2, 0), (), nodes, name="Parkway"),
        _road(4, "n2", "n4", (1, 1), (), nodes),
        _road(5, "n2", "n7", (1, 1), (), nodes),
    ]
    return RoadGraph(nodes, {e.id: e for e in roads}, [])


def test_the_halves_of_a_divided_road_keep_to_their_own_side():
    g = _divided()
    before = measure(g, CFG)["shared_ground"]
    assert len(before) == 1 and before[0]["metres"] > 10.0
    stats = TransitionStats()
    spread_halves(g, CFG, stats)
    assert stats.spread == 1
    assert measure(g, CFG)["shared_ground"] == []
    out, back = g.edges["w2.0"].polyline, g.edges["w3.0"].polyline
    assert out[0][2] > 3.0 and back[-1][2] < -3.0  # traffic leaving keeps right
    assert out[-1] == (100.0, 0.0, 4.0) and back[0] == (100.0, 0.0, -4.0)


def test_halves_already_apart_do_not_move():
    g = _divided(gap=80.0)
    stats = TransitionStats()
    spread_halves(g, CFG, stats)
    assert stats.spread == 0
    assert g.edges["w2.0"].polyline == _divided(gap=80.0).edges["w2.0"].polyline


def test_turn_lanes_are_read_for_the_way_traffic_runs():
    assert _turn_lanes({"turn:lanes": "left|through"}, True, False) == (["left", "through"], [])
    both = {"turn:lanes:forward": "left|", "turn:lanes:backward": "|right"}
    assert _turn_lanes(both, False, False) == (["left", ""], ["", "right"])
    assert _turn_lanes({"turn:lanes:backward": "left|"}, True, True) == (["left", ""], [])
    assert _turn_lanes({}, True, False) == ([], [])


def test_the_report_sets_both_counts_beside_the_previous_packs(caplog):
    now = measure(_crossing((2, 0), (1, 0)), CFG)
    assert "one step 1 (previous pack: not counted)" in compare(now, None)
    assert "one step 1 (previous pack: 0)" in compare(now, {"lane_steps": [], "shared_ground": []})
    assert "went up from 0 to 1" in caplog.text
