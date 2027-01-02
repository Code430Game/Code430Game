"""Fork and merge geometry: ramps peel off the outer edge of the road they leave.

Approach: a node with exactly three roads where two run nearly straight through
and the third (the link) leaves at a shallow angle is a fork (link departs) or a
merge (link arrives). OSM draws the link from the through road's centreline, so
its ribbon starts inside the through road and pokes out of the far side. The
link's end vertex is moved sideways so the link's inner edge sits on the through
road's outer edge (the ramp lane is the outer lane before the gore), and the
move fades out over `blend_m` along the link. The node is tagged "fork" or
"merge" so the game skips the junction polygon there and tapers the through
road's width across it.
"""

from __future__ import annotations

import logging
import math
from dataclasses import dataclass, replace
from itertools import pairwise

from osm_import.config import ImportConfig
from osm_import.graph import Point, RoadEdge, RoadGraph, RoadNode, polyline_length

log = logging.getLogger(__name__)


@dataclass
class ForkStats:
    forks: int = 0
    merges: int = 0


def _unit_from_node(polyline: list[Point], at_start: bool) -> tuple[float, float]:
    """Unit (x, z) direction pointing from the node into the edge."""
    a, b = (polyline[0], polyline[1]) if at_start else (polyline[-1], polyline[-2])
    dx, dz = b[0] - a[0], b[2] - a[2]
    length = math.hypot(dx, dz)
    return (dx / length, dz / length) if length > 0 else (1.0, 0.0)


def shape_forks(graph: RoadGraph, cfg: ImportConfig) -> ForkStats:
    """Tags fork/merge nodes and shifts link ends to the through road's edge. Returns counts."""
    rules = cfg.forks
    stats = ForkStats()
    if not rules:
        return stats
    cos_link = math.cos(math.radians(float(rules.get("max_link_angle_deg", 40.0))))
    cos_through = math.cos(math.radians(float(rules.get("min_through_angle_deg", 140.0))))
    blend = float(rules.get("blend_m", 40.0))
    inc = graph.incident()
    for nid in sorted(graph.nodes):
        eids = inc[nid]
        if len(eids) != 3:
            continue
        arms = []
        for eid in eids:
            e = graph.edges[eid]
            at_start = e.from_node == nid
            arms.append((eid, _unit_from_node(e.polyline, at_start), at_start))
        # The through pair is the most opposite pair; the remaining arm is the link.
        pairs = [(0, 1, 2), (0, 2, 1), (1, 2, 0)]
        dots = [arms[i][1][0] * arms[j][1][0] + arms[i][1][1] * arms[j][1][1] for i, j, _k in pairs]
        best = min(range(3), key=lambda n: dots[n])
        if dots[best] > cos_through:
            continue  # no straight-through pair
        i, j, k = pairs[best]
        link_eid, link_dir, link_at_start = arms[k]
        # The link runs alongside whichever through arm it points most nearly along.
        along = max(
            (arms[i], arms[j]), key=lambda arm: arm[1][0] * link_dir[0] + arm[1][1] * link_dir[1]
        )
        if along[1][0] * link_dir[0] + along[1][1] * link_dir[1] < cos_link:
            continue  # too sharp to be a ramp
        link = graph.edges[link_eid]
        through = graph.edges[along[0]]
        # Lanes to lanes: the ramp lane continues the outer lane, shoulders aside.
        hw_t = (through.width_m - through.shoulder_left_m - through.shoulder_right_m) / 2.0
        hw_l = (link.width_m - link.shoulder_left_m - link.shoulder_right_m) / 2.0
        if hw_l >= hw_t - 0.05:
            continue  # not narrower than the road it leaves: not a ramp
        tx, tz = along[1]
        nx, nz = -tz, tx
        if nx * link_dir[0] + nz * link_dir[1] < 0.0:
            nx, nz = -nx, -nz  # normal toward the link's side
        shift = hw_t - hw_l
        _shift_end(link, link_at_start, nx * shift, nz * shift, blend)
        graph.nodes[nid].junction_type = "fork" if link_at_start else "merge"
        if link_at_start:
            stats.forks += 1
        else:
            stats.merges += 1
    log.info("forks: %d forks, %d merges shaped", stats.forks, stats.merges)
    return stats


@dataclass
class SplitStats:
    splits: int = 0
    narrowed: int = 0  # carriageways that drop lanes before the end
    skipped_sides: int = 0  # carriageway pairs drawn on the wrong sides for right-hand traffic


def shape_splits(graph: RoadGraph, cfg: ImportConfig) -> SplitStats:
    """Lines up a two-way road's end with the one-way carriageways it splits into.

    A node with three roads, one two-way and two one-way carriageways leaving the same way
    within `max_split_angle_deg` of each other, one carrying traffic away from the node and one
    toward it, and the pair roughly opposite the two-way road (`min_through_angle_deg`), is
    where a road divides (#78, Colonel By Drive). OSM draws both carriageways from the two-way
    road's centreline, so their ribbons start on top of each other and the road pinches to one
    carriageway's width at the split. A carriageway wider than its side of the two-way road
    first drops to that side's lanes over a short throat (`_narrow_end`; the game tapers the
    road down to it), then the pair is pushed apart (`_spread`): each keeps to its own side,
    traffic leaving on the right, and their ribbons never overlap. Returns counts.
    """
    rules = cfg.forks
    stats = SplitStats()
    if not rules:
        return stats
    cos_split = math.cos(math.radians(float(rules.get("max_split_angle_deg", 35.0))))
    cos_through = math.cos(math.radians(float(rules.get("min_through_angle_deg", 140.0))))
    blend = float(rules.get("blend_m", 40.0))
    inc = graph.incident()
    for nid in sorted(graph.nodes):
        eids = inc[nid]
        if len(eids) != 3:
            continue
        two_way = [eid for eid in eids if not graph.edges[eid].oneway]
        one_way = sorted(eid for eid in eids if graph.edges[eid].oneway)
        if len(two_way) != 1 or len(one_way) != 2:
            continue
        trunk = graph.edges[two_way[0]]
        a, b = (graph.edges[eid] for eid in one_way)
        if (a.from_node == nid) == (b.from_node == nid):
            continue  # both leave or both arrive: not the two halves of one road
        if min(polyline_length(a.polyline), polyline_length(b.polyline)) < 0.01:
            continue  # two OSM nodes on one spot: no road to shape
        da = _unit_from_node(a.polyline, a.from_node == nid)
        db = _unit_from_node(b.polyline, b.from_node == nid)
        if da[0] * db[0] + da[1] * db[1] < cos_split:
            continue  # too far apart to be one road dividing
        mx, mz = da[0] + db[0], da[1] + db[1]
        m = math.hypot(mx, mz)
        if m < 1e-9:
            continue
        ux, uz = mx / m, mz / m  # the way the divided road leaves the node
        dt = _unit_from_node(trunk.polyline, trunk.from_node == nid)
        if dt[0] * ux + dt[1] * uz > cos_through:
            continue  # the two-way road does not continue straight into the pair
        rx, rz = -uz, ux  # right of travel along u (x east, z south)
        leaving, arriving = (a, b) if a.from_node == nid else (b, a)
        d_leave = da if leaving is a else db
        d_arrive = db if leaving is a else da
        # Right-hand traffic: the carriageway carrying traffic away from the node is the one on
        # the right of u. A pair drawn the other way round is left alone.
        side_leave = d_leave[0] * rx + d_leave[1] * rz
        side_arrive = d_arrive[0] * rx + d_arrive[1] * rz
        if side_leave < side_arrive:
            stats.skipped_sides += 1
            continue
        hw_t = trunk.width_m / 2.0
        ends = []
        for edge in (leaving, arriving):
            wide = edge
            side, lanes, shoulder = _side(trunk, (trunk.to_node == nid) == (edge is leaving))
            if edge.width_m > side + 0.05:
                if edge.lanes_forward < lanes:  # fewer lanes on wider ground: none are added
                    side = (side - shoulder) * edge.lanes_forward / lanes + shoulder
                    lanes = edge.lanes_forward
                edge = _narrow_end(graph, edge, nid, side, lanes, shoulder, rules)
                stats.narrowed += 1
            ends.append(_End(edge, wide, nid, max(hw_t - edge.width_m / 2.0, 0.0)))
        _spread(graph, ends[0], ends[1], rules, blend)
        inc = graph.incident()
        stats.splits += 1
    log.info(
        "splits: %d roads dividing shaped, %d carriageways narrowed (%d on the wrong sides, left)",
        stats.splits,
        stats.narrowed,
        stats.skipped_sides,
    )
    return stats


@dataclass
class _End:
    """One carriageway's end at the node where the road divides."""

    edge: RoadEdge  # the edge at the node: the throat, or the whole carriageway
    wide: RoadEdge  # the carriageway beyond the throat (the same edge when there is none)
    node: str
    shift: float  # sideways move that puts its outer edge on the two-way road's edge


def _side(road: RoadEdge, forward: bool) -> tuple[float, int, float]:
    """One direction of a two-way road: its width with its shoulder, its lanes, that shoulder."""
    lanes = max(road.lanes_forward if forward else road.lanes_backward, 1)
    total = max(road.lanes_forward, 1) + max(road.lanes_backward, 1)
    shoulders = road.shoulder_left_m + road.shoulder_right_m
    shoulder = road.shoulder_right_m if forward else road.shoulder_left_m
    return (road.width_m - shoulders) / total * lanes + shoulder, lanes, shoulder


def _narrow_end(
    graph: RoadGraph,
    edge: RoadEdge,
    nid: str,
    width: float,
    lanes: int,
    shoulder: float,
    rules: dict,
) -> RoadEdge:
    """Cuts the last `throat_m` off `edge` at node `nid` as an edge of its own, `width` wide with
    `lanes` lanes and an outer `shoulder`, and returns it. An edge too short to cut is narrowed whole."""
    throat = float(rules.get("throat_m", 12.0))
    slim = {
        "lanes_forward": lanes,
        "lanes_backward": 0,
        "width_m": width,
        "shoulder_left_m": 0.0,
        "shoulder_right_m": shoulder,
    }
    if polyline_length(edge.polyline) < throat * 3.0:
        set_profile(edge, slim)
        return edge
    return cut_end(graph, edge, nid, throat, slim, _new_ids(graph, edge, nid))


def set_profile(edge: RoadEdge, slim: dict) -> None:
    """Gives an edge fewer lanes: the fields in `slim`. A reserved lane that is gone ends."""
    for key, value in _without_lost_bus_lane(edge, slim).items():
        setattr(edge, key, value)


def _without_lost_bus_lane(edge: RoadEdge, slim: dict) -> dict:
    lanes = slim["lanes_forward"]
    if edge.bus == "lane" and lanes < edge.lanes_forward and (lanes == 1 or edge.bus_lane >= lanes):
        return slim | {"bus": "", "bus_lane": -1}  # a busway stays one
    return slim


def cut_end(
    graph: RoadGraph, edge: RoadEdge, nid: str, length: float, slim: dict, ids: tuple[str, str]
) -> RoadEdge:
    """Cuts the last `length` metres off `edge` at node `nid` as an edge of its own with the
    fields in `slim`, and returns it. `ids` names the joint between the two and the new edge."""
    slim = _without_lost_bus_lane(edge, slim)
    at_start = edge.from_node == nid
    total = polyline_length(edge.polyline)
    pl, cut = _with_vertex(edge.polyline, length if at_start else total - length)
    mid, end_id = ids
    graph.nodes[mid] = RoadNode(mid, pl[cut], [], junction_type="pass_through")
    if at_start:
        end = replace(edge, id=end_id, to_node=mid, polyline=pl[: cut + 1], **slim)
        end.control_to = "none"
        edge.from_node, edge.polyline, edge.control_from = mid, pl[cut:], "none"
    else:
        end = replace(edge, id=end_id, from_node=mid, polyline=pl[cut:], **slim)
        end.control_from = "none"
        edge.to_node, edge.polyline, edge.control_to = mid, pl[: cut + 1], "none"
    end.length_m = polyline_length(end.polyline)
    edge.length_m = polyline_length(edge.polyline)
    graph.edges[end.id] = end
    for stop in graph.bus_stops:
        if stop["edge"] == edge.id:
            near = [_nearest(e.polyline, stop["position"])[0] for e in (edge, end)]
            away = [math.dist(q[::2], stop["position"][::2]) for q in near]
            if away[1] < away[0]:
                stop["edge"] = end.id
    return end


def _new_ids(graph: RoadGraph, edge: RoadEdge, nid: str) -> tuple[str, str]:
    """Ids for a throat's joint and its edge, of the forms the pack format allows. The joint's is
    made from the node's own, past any OSM id."""
    kind = "91" if nid[0] == "c" else "90"
    joint = f"n{kind}{int(nid[1:]):012d}{0 if edge.from_node == nid else 1}"
    return joint, next_edge_id(graph, edge)


def next_edge_id(graph: RoadGraph, edge: RoadEdge) -> str:
    """The next free edge id of this edge's way."""
    way = edge.id.split(".")[0] + "."
    used = [int(i[len(way) :].split("b")[0]) for i in graph.edges if i.startswith(way)]
    return f"{way}{max(used) + 1}"


def _spread(graph: RoadGraph, a: _End, b: _End, rules: dict, blend: float) -> None:
    """Pushes two opposing carriageways apart, each to the right of its own travel, until their
    ribbons clear each other: by their half widths at every station (the game's taper included)
    plus a median that opens up over the taper."""
    paths = [_path(graph, end, rules) for end in (a, b)]
    moved = []
    for n, end in enumerate((a, b)):
        pts, own, joint, half = paths[n]
        other, _own, _joint, other_half = paths[1 - n]
        total = _walked(pts)[-1]
        # Past the other carriageway's end there is nothing to keep clear of.
        beside = _walked(other)[-1]
        out, at = [], 0
        for i, (p, s) in enumerate(zip(pts, _walked(pts), strict=True)):
            q = pts[max(i - 1, 0)], pts[min(i + 1, len(pts) - 1)]
            dx, dz = q[1][0] - q[0][0], q[1][2] - q[0][2]
            m = math.hypot(dx, dz) or 1.0
            # Outward is right of travel; the path runs away from the node.
            way = 1.0 if end.edge.from_node == end.node else -1.0
            rx, rz = -dz / m * way, dx / m * way
            near, station = _nearest(other, p)
            gap = (p[0] - near[0]) * rx + (p[2] - near[2]) * rz
            median = float(rules.get("median_gap_m", 1.0)) * min(s / blend, 1.0)
            need = half(s) + other_half(station) + median
            lined = max(1.0 - s / blend, 0.0)  # onto the two-way road's edge, fading out
            short = max(need - gap - (a.shift + b.shift) * lined, 0.0)
            short *= min(max(beside - s, 0.0) / min(blend, beside / 3.0), 1.0)
            push = end.shift * lined + short / 2.0
            # The far end stays where the map has it.
            push *= min((total - s) / min(blend, total / 3.0), 1.0)
            if i == joint:
                at = len(out)
            if own[i] or push > 0.01:  # an added vertex stays only where the road moved
                out.append((p[0] + rx * push, p[1], p[2] + rz * push))
        moved.append((out, at))
    for end, (pts, at) in zip((a, b), moved, strict=True):
        _set_path(graph, end, pts, at)


def _path(graph: RoadGraph, end: _End, rules: dict):
    """The carriageway from the node outward: its points about `spread_step_m` apart, which of
    them are the road's own, the index of the throat's far end, and the half width at a distance
    from the node, as the game draws it."""
    pts = _outward(end.edge, end.node)
    throat = polyline_length(pts)
    last = len(pts) - 1
    if end.wide is not end.edge:
        pts = pts + _outward(end.wide, _far_node(end))[1:]
    step = float(rules.get("spread_step_m", 5.0))
    dense, own, joint = [pts[0]], [True], 0
    for n, (p, q) in enumerate(pairwise(pts), start=1):
        parts = max(math.ceil(math.hypot(q[0] - p[0], q[2] - p[2]) / step), 1)
        dense += [
            tuple(p[k] + (q[k] - p[k]) * i / parts for k in range(3)) for i in range(1, parts)
        ]
        dense.append(q)
        own += [False] * (parts - 1) + [True]
        if n == last:
            joint = len(dense) - 1
    narrow, wide = end.edge.width_m / 2.0, end.wide.width_m / 2.0
    far = end.wide.to_node if end.edge.from_node == end.node else end.wide.from_node
    crossing = len(graph.incident()[far]) > 2 and graph.nodes[far].junction_type == "junction"
    taper = _taper_m(end.wide, rules, crossing)

    def half(s: float) -> float:
        if end.wide is end.edge or s <= throat:
            return narrow
        return narrow + (wide - narrow) * min((s - throat) / taper, 1.0)

    return dense, own, joint, half


def _taper_m(edge: RoadEdge, rules: dict, crossing: bool) -> float:
    """How long the game takes to narrow this road (`RoadMeshBuilder.taper_length_for_speed`):
    at most half of what a crossing at its far end leaves of it, which is not known yet."""
    low, high = rules.get("taper_m", [25.0, 80.0])
    slow, fast = rules.get("taper_kph", [50.0, 100.0])
    t = min(max((edge.speed_kph - slow) / (fast - slow), 0.0), 1.0)
    left = polyline_length(edge.polyline)
    if crossing:
        left = max(left - float(rules.get("trim_allowance_m", 20.0)), left / 4.0)
    return min(low + (high - low) * t, left / 2.0)


def _far_node(end: _End) -> str:
    return end.edge.to_node if end.edge.from_node == end.node else end.edge.from_node


def _outward(edge: RoadEdge, nid: str) -> list[Point]:
    return list(edge.polyline) if edge.from_node == nid else list(reversed(edge.polyline))


def _walked(pts: list[Point]) -> list[float]:
    """Distance along the points to each of them, in plan."""
    out = [0.0]
    for p, q in pairwise(pts):
        out.append(out[-1] + math.hypot(q[0] - p[0], q[2] - p[2]))
    return out


def _nearest(pts: list[Point], p: Point) -> tuple[Point, float]:
    """The nearest point to `p` on the line through `pts`, and its distance along it."""
    best, found, walked = math.inf, (pts[0], 0.0), 0.0
    for a, b in pairwise(pts):
        dx, dz = b[0] - a[0], b[2] - a[2]
        seg = math.hypot(dx, dz)
        if seg < 1e-9:
            continue
        t = min(max(((p[0] - a[0]) * dx + (p[2] - a[2]) * dz) / seg**2, 0.0), 1.0)
        q = (a[0] + dx * t, a[1], a[2] + dz * t)
        d = math.hypot(p[0] - q[0], p[2] - q[2])
        if d < best:
            best, found = d, (q, walked + seg * t)
        walked += seg
    return found


def _with_vertex(pts: list[Point], at: float) -> tuple[list[Point], int]:
    """The points with a vertex `at` metres along, and its index."""
    walked = _walked(pts)
    for i in range(1, len(pts)):
        if walked[i] < at - 1e-6:
            continue
        if walked[i] - at < 0.5 and i < len(pts) - 1:
            return list(pts), i
        a, b = pts[i - 1], pts[i]
        t = (at - walked[i - 1]) / (walked[i] - walked[i - 1])
        q = tuple(a[k] + (b[k] - a[k]) * t for k in range(3))
        return [*pts[:i], q, *pts[i:]], i
    return list(pts), len(pts) - 1


def _set_path(graph: RoadGraph, end: _End, pts: list[Point], count: int) -> None:
    """Writes the moved points back to the throat (up to index `count`) and the carriageway."""
    if end.wide is end.edge:
        end.edge.polyline = pts if end.edge.from_node == end.node else pts[::-1]
        end.edge.length_m = polyline_length(pts)
        return
    joint = _far_node(end)
    parts = ((end.edge, pts[: count + 1], end.node), (end.wide, pts[count:], joint))
    for edge, part, start in parts:
        edge.polyline = part if edge.from_node == start else part[::-1]
        edge.length_m = polyline_length(part)
    graph.nodes[joint].position = pts[count]


def _shift_end(edge, at_start: bool, sx: float, sz: float, blend: float) -> None:
    """Moves the end vertex by (sx, sz) and fades the move out over `blend` metres."""
    pl = list(edge.polyline)
    if not at_start:
        pl.reverse()
    # A vertex at the end of the blend keeps the peel shape when the first segment is long.
    walked = 0.0
    out = [pl[0]]
    inserted = False
    for a, b in pairwise(pl):
        seg = math.hypot(b[0] - a[0], b[2] - a[2])
        if not inserted and walked < blend < walked + seg:
            t = (blend - walked) / seg
            out.append(
                (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t)
            )
            inserted = True
        out.append(b)
        walked += seg
    walked = 0.0
    shifted = []
    prev = None
    for p in out:
        if prev is not None:
            walked += math.hypot(p[0] - prev[0], p[2] - prev[2])
        f = max(0.0, 1.0 - walked / blend) if blend > 0 else 0.0
        shifted.append((p[0] + sx * f, p[1], p[2] + sz * f))
        prev = p
    if not at_start:
        shifted.reverse()
    edge.polyline = shifted
