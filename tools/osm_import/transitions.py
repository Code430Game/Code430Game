"""Roads that change lanes at an intersection, and divided roads that reach one (add-lane-transitions).

Approach: OSM changes a road's lane count at a node, so at an intersection the road's edge jumps
sideways by a lane or more. The game narrows a road gradually, merges its traffic and draws its
lines wherever two pieces meet end to end, so nothing new is drawn here: `shape_lane_changes` cuts
a short piece off the wider road beside the intersection and gives it the lanes that carry on
across. The narrowing then happens past that piece, clear of the intersection.

Each direction is judged by itself. Traffic leaving the intersection cannot use more lanes than
arrive, so the added ones open beyond it. Of the lanes arriving, those that only turn there
(`turn:lanes`; without that tag, any extra lane at traffic lights, or as many as a road parting
at a shallow angle takes) stay to the end, and the others
merge before it.

`spread_halves` keeps the two one-way halves of a divided road beside each other where they end at
one point of an intersection with four or more roads; forks.shape_splits does it where a two-way
road divides. `measure` counts what is left of both problems, for the validation report.
"""

from __future__ import annotations

import logging
import math
from dataclasses import dataclass

from osm_import import junctions
from osm_import.config import ImportConfig
from osm_import.forks import (
    _End,
    _nearest,
    _outward,
    _spread,
    _walked,
    cut_end,
    next_edge_id,
    set_profile,
)
from osm_import.graph import RoadEdge, RoadGraph, polyline_length

log = logging.getLogger(__name__)


@dataclass
class TransitionStats:
    cut: int = 0  # ends given the lanes that carry on
    narrowed_whole: int = 0  # short pieces between two narrower ones
    turn_lanes: int = 0  # ends left wide for the lanes that turn
    too_short: int = 0  # steps left: no room to narrow
    spread: int = 0  # divided roads kept apart


def _heading(edge: RoadEdge, nid: str, reach: float) -> tuple[float, float]:
    """Unit (x, z) direction from the node to the point about `reach` metres down the edge."""
    pts = _outward(edge, nid)
    far = next((p for p, s in zip(pts, _walked(pts), strict=True) if s >= reach), pts[-1])
    dx, dz = far[0] - pts[0][0], far[2] - pts[0][2]
    m = math.hypot(dx, dz)
    return (dx / m, dz / m) if m > 1e-9 else (1.0, 0.0)


def _dot(a: tuple[float, float], b: tuple[float, float]) -> float:
    return a[0] * b[0] + a[1] * b[1]


def _intersections(graph: RoadGraph) -> list[tuple[str, list[str]]]:
    """Nodes drawn as intersections, with their edges (a loop back to the node left out)."""
    out = []
    for nid, eids in sorted(graph.incident().items()):
        if len(eids) >= 3 and graph.nodes[nid].junction_type not in ("fork", "merge"):
            own = [e for e in eids if graph.edges[e].from_node != graph.edges[e].to_node]
            out.append((nid, sorted(own)))
    return out


def _through_pairs(
    graph: RoadGraph, nid: str, eids: list[str], rules: dict
) -> list[tuple[RoadEdge, RoadEdge]]:
    """Roads that carry on across the node: each is the other's straightest way on."""
    skip = set(rules["skip_classes"])
    arms = {e: _heading(graph.edges[e], nid, float(rules["heading_m"])) for e in eids}
    limit = math.cos(math.radians(float(rules["min_through_angle_deg"])))
    best = {
        e: min((o for o in arms if o != e), key=lambda o: (_dot(arms[e], arms[o]), o), default=None)
        for e in arms
    }
    pairs = []
    for e, o in best.items():
        if o is None or best[o] != e or e > o or _dot(arms[e], arms[o]) > limit:
            continue
        a, b = graph.edges[e], graph.edges[o]
        # Where a two-way road meets one direction of a divided one, the other half carries on
        # the rest of it: that is spread_halves' place.
        if a.oneway == b.oneway and not {a.road_class, b.road_class} & skip:
            pairs.append((a, b))
    return pairs


def _lanes_at(edge: RoadEdge, nid: str) -> tuple[int, int, list[str]]:
    """Lanes arriving at the node, lanes leaving it, and what the arriving ones are for."""
    if edge.to_node == nid:
        return edge.lanes_forward, edge.lanes_backward, edge.turns_forward
    return edge.lanes_backward, edge.lanes_forward, edge.turns_backward


def _turning(turns: list[str], lanes: int, extra: int, signals: bool) -> int:
    """How many of the arriving lanes only turn at the intersection."""
    if len(turns) == lanes:
        straight = {"", "none", "through", "merge_to_left", "merge_to_right"}
        return sum(1 for t in turns if not straight & set(t.split(";")))
    return extra if signals else 0


def _branching(
    graph: RoadGraph, edge: RoadEdge, other: RoadEdge, nid: str, rules: dict
) -> tuple[int, int]:
    """Lanes that part from this road at the node, and lanes that join it there, on roads running
    nearly its way (`branch_angle_deg`): where a street divides or two come together, its extra
    lanes are theirs."""
    reach = float(rules["heading_m"])
    limit = math.cos(math.radians(float(rules["branch_angle_deg"])))
    dx, dz = _heading(edge, nid, reach)
    skip = set(rules["skip_classes"])
    parting = joining = 0
    for eid in graph.incident()[nid]:
        arm = graph.edges[eid]
        if arm is edge or arm is other or arm.road_class in skip or arm.from_node == arm.to_node:
            continue
        # Ahead of traffic arriving on `edge`, which is also where traffic leaving on it comes from.
        if _dot(_heading(arm, nid, reach), (-dx, -dz)) >= limit:
            into, away, _ = _lanes_at(arm, nid)
            parting += away
            joining += into
    return parting, joining


def _wanted(
    graph: RoadGraph, edge: RoadEdge, other: RoadEdge, nid: str, rules: dict
) -> tuple[int, int, int]:
    """Lanes (arriving, leaving) the edge should have at the node to carry on into `other`, and
    how many of the arriving ones stay only to turn."""
    arriving, leaving, turns = _lanes_at(edge, nid)
    other_in, other_out, _ = _lanes_at(other, nid)
    control = edge.control_to if edge.to_node == nid else edge.control_from
    signals = "signals" in (control, graph.nodes[nid].control)
    extra = max(arriving - other_out, 0) if other_out else 0
    parting, joining = _branching(graph, edge, other, nid, rules)
    turning = min(max(_turning(turns, arriving, extra, signals), parting), extra)
    fed = min(leaving, other_in + joining) if other_in else leaving
    return arriving - extra + turning, fed, turning


def _profile(edge: RoadEdge, nid: str, arriving: int, leaving: int) -> dict:
    """The edge's lane and width fields with this many lanes at the node, each as wide as now."""
    shoulders = edge.shoulder_left_m + edge.shoulder_right_m
    lane = (edge.width_m - shoulders) / max(edge.lanes_forward + edge.lanes_backward, 1)
    forward, backward = (arriving, leaving) if edge.to_node == nid else (leaving, arriving)
    return {
        "lanes_forward": forward,
        "lanes_backward": backward,
        "width_m": lane * (forward + backward) + shoulders,
    }


def _steps(graph: RoadGraph, rules: dict):
    """Every end that is wider than what carries on across: (node, edge, arriving, leaving, turning)."""
    for nid, eids in _intersections(graph):
        for a, b in _through_pairs(graph, nid, eids, rules):
            for edge, other in ((a, b), (b, a)):
                arriving, leaving, turning = _wanted(graph, edge, other, nid, rules)
                if edge.tunnel or edge.width_m - other.width_m < float(rules["min_step_m"]):
                    continue
                yield nid, edge, arriving, leaving, turning


def shape_lane_changes(graph: RoadGraph, cfg: ImportConfig) -> TransitionStats:
    """Moves each change of lanes from an intersection to the road beside it. Returns counts."""
    rules = cfg.transitions
    stats = TransitionStats()
    if not rules:
        return stats
    steps = list(_steps(graph, rules))
    wanted = {(edge.id, nid): (arr, leave) for nid, edge, arr, leave, _ in steps}
    joints: dict[str, int] = {}
    # Edge ids change as ends are cut: the edge objects stay, and keep the part far from `nid`.
    for nid, edge, arriving, leaving, turning in steps:
        now_in, now_out, _ = _lanes_at(edge, nid)
        stats.turn_lanes += turning
        if (arriving, leaving) == (now_in, now_out) or nid not in (edge.from_node, edge.to_node):
            continue
        slim = _profile(edge, nid, arriving, leaving)
        trim = junctions.build_one(graph, nid, graph.incident()[nid]).trims.get(edge.id, 0.0)
        length = trim + float(rules["past_trim_m"])
        room = polyline_length(edge.polyline) - length
        far = edge.from_node if edge.to_node == nid else edge.to_node
        if len(graph.incident()[far]) > 2:
            room -= junctions.build_one(graph, far, graph.incident()[far]).trims.get(edge.id, 0.0)
        if room >= float(rules["min_taper_m"]):
            n = joints[nid] = joints.get(nid, -1) + 1
            kind = "93" if nid[0] == "c" else "92"
            joint = f"n{kind}{int(nid[1:]):012d}{n}"
            cut_end(graph, edge, nid, length, slim, (joint, next_edge_id(graph, edge)))
            stats.cut += 1
        elif wanted.get((edge.id, far)) == (leaving, arriving):
            set_profile(edge, slim)  # a bulge between two narrower pieces: no lane goes anywhere
            stats.narrowed_whole += 1
        else:
            stats.too_short += 1
    log.info(
        "lane changes: %d moved off intersections, %d short pieces narrowed, %d turn lanes kept, "
        "%d too short",
        stats.cut,
        stats.narrowed_whole,
        stats.turn_lanes,
        stats.too_short,
    )
    return stats


def _halves(graph: RoadGraph, nid: str, eids: list[str], rules: dict):
    """Pairs of one-way edges leaving the node the same way, one carrying traffic away on the
    right and one bringing it back on the left: (leaving, arriving)."""
    limit = math.cos(math.radians(float(rules["max_halves_angle_deg"])))
    skip = set(rules["skip_classes"])
    ways = [graph.edges[e] for e in eids if graph.edges[e].oneway]
    for out in ways:
        for back in ways:
            if (
                out.from_node != nid
                or back.to_node != nid
                or {out.road_class, back.road_class} & skip
            ):
                continue
            if out.road_class != back.road_class and (out.name is None or out.name != back.name):
                continue
            reach = float(rules["heading_m"])
            a, b = _heading(out, nid, reach), _heading(back, nid, reach)
            if _dot(a, b) < limit:
                continue
            # Right of travel, x east and z south: the leaving half lies clockwise of the other.
            if b[0] * a[1] - b[1] * a[0] < 0.0:
                continue
            yield out, back


def spread_halves(graph: RoadGraph, cfg: ImportConfig, stats: TransitionStats) -> None:
    """Pushes the halves of a divided road apart where they run into an intersection together."""
    rules = cfg.transitions
    if not rules:
        return
    blend = float(cfg.forks.get("blend_m", 40.0))
    for nid, eids in _intersections(graph):
        two_way = [e for e in eids if not graph.edges[e].oneway]
        if len(eids) == 3 and len(two_way) == 1:
            continue  # a road dividing: forks.shape_splits lines it up
        used: set[str] = set()
        for out, back in list(_halves(graph, nid, eids, rules)):
            if used & {out.id, back.id} or _shared(graph, nid, out, back, rules) <= 0.0:
                continue
            used |= {out.id, back.id}
            _spread(graph, _End(out, out, nid, 0.0), _End(back, back, nid, 0.0), cfg.forks, blend)
            stats.spread += 1
    log.info("divided roads: %d kept apart at intersections", stats.spread)


def _shared(graph: RoadGraph, nid: str, out: RoadEdge, back: RoadEdge, rules: dict) -> float:
    """How many metres of the two halves' approach share ground outside the intersection."""
    trims = junctions.build_one(graph, nid, graph.incident()[nid]).trims
    step = 1.0
    a, b = _outward(out, nid), _outward(back, nid)
    start = max(trims.get(out.id, 0.0), trims.get(back.id, 0.0))
    end = min(polyline_length(a), polyline_length(b), float(rules["look_m"]))
    limit = (out.width_m + back.width_m) / 2.0 - float(rules["shared_m"])
    shared, s = 0.0, start
    while s < end:
        p = junctions._point_at(a, s)
        if _distance(b, p) < limit:
            shared += step
        s += step
    return shared


def _distance(pts: list, p) -> float:
    q, _ = _nearest(pts, p)
    return math.hypot(p[0] - q[0], p[2] - q[2])


def measure(graph: RoadGraph, cfg: ImportConfig) -> dict:
    """What is left: lane changes made in one step at an intersection, and divided roads whose
    halves share ground on the way to one."""
    rules = cfg.transitions
    if not rules:
        return {}
    steps = []
    for nid, edge, arriving, leaving, _turning_lanes in _steps(graph, rules):
        now_in, now_out, _ = _lanes_at(edge, nid)
        if (arriving, leaving) != (now_in, now_out):
            steps.append({"node": nid, "edge": edge.id, "name": edge.name})
    shared = []
    for nid, eids in _intersections(graph):
        for out, back in _halves(graph, nid, eids, rules):
            metres = _shared(graph, nid, out, back, rules)
            if metres > 0.0:
                shared.append({"node": nid, "name": out.name, "metres": round(metres, 1)})
    return {"lane_steps": steps, "shared_ground": shared}


def compare(now: dict, previous: dict | None) -> str:
    """One line for the export's output: what is left, beside the previous pack's counts. A pack
    made before these were counted says so."""
    parts = []
    for key, label in (
        ("lane_steps", "lanes changing in one step"),
        ("shared_ground", "divided roads sharing ground"),
    ):
        count = len(now.get(key, []))
        was = "not counted" if not previous else str(len(previous.get(key, [])))
        parts.append(f"{label} {count} (previous pack: {was})")
        if previous and count > len(previous.get(key, [])):
            log.warning("transitions: %s went up from %s to %d", label, was, count)
    return "transitions: " + "; ".join(parts)
