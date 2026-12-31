"""Race circuits: facility names, laps and the paddock showroom (add-race-tracks).

Approach: a facility is a named sports centre or track area, or any named area for motor sport.
Every raceway edge whose middle lies in one carries its name as `circuit`. Loops are found by
driving: from each raceway edge, take the one that carries on (the same OSM way first, then the
same name, then the straightest; a pit lane only when nothing else does) until the drive comes back to an edge it has driven. Every
driven edge has exactly one successor, so the loops found this way never overlap, and a pit lane
or a short cut, which leads onto a loop but not back to itself, is never part of one. Each loop
becomes a lap for the game's lap timer, with its line at the mapped start, else where the pit
lane comes back onto the loop, else in the middle of the longest straight.
"""

from __future__ import annotations

import itertools
import math
import re
import unicodedata
from dataclasses import dataclass, field

from shapely.geometry import LineString, MultiPolygon, Polygon
from shapely.ops import unary_union

from osm_import.config import ImportConfig
from osm_import.graph import RoadEdge, RoadGraph
from osm_import.osm_data import BBox, OsmData
from osm_import.projection import Projector
from osm_import.water import assemble_rings

RACEWAY = "raceway"
FACILITY_LEISURE = ("sports_centre", "track")
UNNAMED_LOOP = "Race track"
LINE_MARGIN_M = 2.0  # the start line reaches this far past the track's edges
STRAIGHT_TURN_DEG = 2.0  # a straight ends where the track has turned this much
STALL_AREA_M2 = 25.0  # lot area per stall with its share of the aisle, for the report's estimate
START_NAME = re.compile(r"\b(start|finish|timing)\b", re.IGNORECASE)
PIT_NAME = re.compile(r"\bpits?\b|\bpit ?lane\b|boxengasse|voie des stands", re.IGNORECASE)
PIT_LANE_NAME = re.compile(r"\bpit ?lane\b|boxengasse|voie des stands", re.IGNORECASE)
PIT_VALUES = ("pit_lane", "pit", "pitlane")

Step = tuple[str, bool]  # an edge, and whether it is driven from its `from` node


@dataclass
class Facility:
    name: str
    area: Polygon | MultiPolygon
    osm_id: int


@dataclass
class Loop:
    steps: list[Step]
    length_m: float
    name: str = UNNAMED_LOOP
    circuit: str = ""


@dataclass
class Circuits:
    facilities: list[Facility] = field(default_factory=list)
    loops: list[Loop] = field(default_factory=list)
    laps: list[dict] = field(default_factory=list)

    def laps_dict(self) -> dict:
        return {"schema_version": 0, "laps": self.laps}


def has_raceway(data: OsmData) -> bool:
    """Whether the extract has any raceway: without one there is nothing to look up."""
    return any(w.tags.get("highway") == RACEWAY for w in data.ways.values())


def facilities_query(bbox: BBox) -> str:
    """Named areas that may be motorsport facilities, with full geometry."""
    b = bbox.overpass()
    parts = [
        f'{kind}["name"]["leisure"~"^({"|".join(FACILITY_LEISURE)})$"]({b});'
        f'{kind}["name"]["sport"~"motor"]({b});'
        for kind in ("way", "relation")
    ]
    return f"[out:json][timeout:180];({''.join(parts)});out body geom;"


def build_facilities(payload: dict, proj: Projector) -> list[Facility]:
    """The payload's facilities as local polygons, smallest first."""
    out = []
    for el in payload.get("elements", []):
        tags = el.get("tags", {})
        motor = "motor" in tags.get("sport", "").split(";")
        if not tags.get("name") or "highway" in tags:
            continue
        if tags.get("leisure") not in FACILITY_LEISURE and not motor:
            continue
        if el["type"] == "relation":
            outers, inners, _ = assemble_rings(el.get("members", []))
        else:
            ring = [(p["lat"], p["lon"]) for p in el.get("geometry", [])]
            if len(ring) < 4 or ring[0] != ring[-1]:
                continue
            outers, inners = [ring], []
        shells = [Polygon([proj.to_local(*p) for p in r]).buffer(0) for r in outers if len(r) > 3]
        holes = [Polygon([proj.to_local(*p) for p in r]).buffer(0) for r in inners if len(r) > 3]
        area = unary_union(shells).difference(unary_union(holes))
        if not area.is_empty:
            out.append(Facility(tags["name"], area, el["id"]))
    return sorted(out, key=lambda f: (f.area.area, f.osm_id))


def build_circuits(
    graph: RoadGraph,
    data: OsmData,
    proj: Projector,
    cfg: ImportConfig,
    facilities: list[Facility],
) -> Circuits:
    """Name the graph's raceways and make a lap of every closed loop. Changes edges in place."""
    out = Circuits(facilities)
    raceways = [e for _, e in sorted(graph.edges.items()) if e.road_class == RACEWAY]
    for e in raceways:
        middle = LineString([(p[0], p[2]) for p in e.polyline]).interpolate(0.5, normalized=True)
        e.circuit = next((f.name for f in facilities if f.area.covers(middle)), "")
    out.loops = _find_loops(raceways, data)
    ids: set[str] = set()
    for loop in out.loops:
        edges = [graph.edges[eid] for eid, _ in loop.steps]
        _name_loop(loop, edges)
        for e in edges:
            e.name = e.name or loop.name
        at, direction, width = _start_line(loop, graph, raceways, data, proj)
        slug = lap_id = _slug(loop.name)
        for n in itertools.count(2):
            if lap_id not in ids:
                break
            lap_id = f"{slug}-{n}"
        ids.add(lap_id)
        out.laps.append(
            {
                "id": lap_id,
                "name": loop.name,
                "start": {"x": round(at[0], 2), "z": round(at[1], 2)},
                "direction": {"x": round(direction[0], 4), "z": round(direction[1], 4)},
                "half_width_m": round(width / 2 + LINE_MARGIN_M, 2),
                "loop_names": sorted({e.name for e in edges}),
            }
        )
    return out


def showroom_lots(circuits: Circuits, lots: list) -> list[str]:
    """Ids of the paddock lots that show every car: the surface lots with their middle inside a
    facility that has a loop, largest first."""
    names = {loop.circuit for loop in circuits.loops if loop.circuit}
    areas = [f.area for f in circuits.facilities if f.name in names]
    found = []
    for lot in lots:
        shape = Polygon(lot.rings[0], lot.rings[1:]).buffer(0)
        if lot.kind == "surface" and any(a.covers(shape.centroid) for a in areas):
            found.append((-round(shape.area, 2), lot.osm_id, lot.id))
    return [lot_id for _, _, lot_id in sorted(found)]


def stalls_estimate(lots: list) -> int:
    """About how many stalls the lots hold: the tagged capacity, else from the area (the game
    lays the stalls out itself)."""
    return sum(
        lot.capacity
        if lot.capacity is not None
        else int(Polygon(lot.rings[0], lot.rings[1:]).buffer(0).area / STALL_AREA_M2)
        for lot in lots
    )


def _find_loops(raceways: list[RoadEdge], data: OsmData) -> list[Loop]:
    """Every closed loop, longest first."""
    leaving: dict[str, list[tuple[RoadEdge, bool]]] = {}
    for e in raceways:
        leaving.setdefault(e.from_node, []).append((e, True))
        if not e.oneway:
            leaving.setdefault(e.to_node, []).append((e, False))
    by_id = {e.id: e for e in raceways}
    pits = {e.id for e in raceways if _is_pit_lane(e, data)}
    follows: dict[Step, Step | None] = {}
    for e in raceways:
        for forward in (True, False) if not e.oneway else (True,):
            follows[(e.id, forward)] = _carries_on(e, forward, leaving, pits)
    loops: list[Loop] = []
    taken: set[frozenset[str]] = set()
    done: set[Step] = set()
    for first in follows:
        trail: list[Step] = []
        at: Step | None = first
        while at is not None and at not in done:
            done.add(at)
            trail.append(at)
            at = follows[at]
        if at is None or at not in trail:
            continue
        steps = trail[trail.index(at) :]
        edge_set = frozenset(eid for eid, _ in steps)
        if edge_set in taken:
            continue  # a two-way loop, driven the other way round
        taken.add(edge_set)
        loops.append(Loop(steps, sum(by_id[eid].length_m for eid, _ in steps)))
    return sorted(loops, key=lambda lp: (-lp.length_m, lp.steps[0]))


def _carries_on(e: RoadEdge, forward: bool, leaving: dict, pits: set[str]) -> Step | None:
    """The edge a driver staying on the track takes at the end of `e`."""
    arriving = _heading(_driven(e, forward), at_end=True)
    options = []
    for other, other_forward in leaving.get(e.to_node if forward else e.from_node, []):
        if other is e and other_forward != forward:
            continue  # back the way it came
        away = _heading(_driven(other, other_forward), at_end=False)
        straight = arriving[0] * away[0] + arriving[1] * away[1]
        same_way = other.osm_way_id == e.osm_way_id
        same_name = e.name is not None and other.name == e.name
        options.append(
            (
                (other.id in pits, not same_way, not same_name, -straight, other.id),
                (other.id, other_forward),
            )
        )
    return min(options)[1] if options else None


def _name_loop(loop: Loop, edges: list[RoadEdge]) -> None:
    """The circuit's name (the longest stretch's when a loop crosses facilities), else the
    longest named piece's."""
    for attr in ("circuit", "name"):
        lengths: dict[str, float] = {}
        for e in edges:
            if getattr(e, attr):
                lengths[getattr(e, attr)] = lengths.get(getattr(e, attr), 0.0) + e.length_m
        if lengths:
            loop.name = min(lengths, key=lambda n: (-lengths[n], n))
            if attr == "circuit":
                loop.circuit = loop.name
            return


def _start_line(
    loop: Loop, graph: RoadGraph, raceways: list[RoadEdge], data: OsmData, proj: Projector
) -> tuple[tuple[float, float], tuple[float, float], float]:
    """(point, unit direction of travel, track width) of the loop's start line."""
    by_id = {e.id: e for e in raceways}
    driven = [(by_id[eid], _driven(by_id[eid], forward)) for eid, forward in loop.steps]
    marks = _mapped_starts(loop, by_id, data, proj) or _pit_exits(loop, by_id, data)
    if marks:
        # The first mark, on the loop's nearest segment.
        best = None
        for e, points in driven:
            for a, b in itertools.pairwise(points):
                at, d = _onto(marks[0], a, b)
                if best is None or d < best[0]:
                    best = (d, at, _unit(a, b), e.width_m)
        return best[1], best[2], best[3]
    # The middle of the longest straight: a run whose heading stays near its first segment's.
    flat = [(a, b, e.width_m) for e, points in driven for a, b in itertools.pairwise(points)]
    best_run: tuple[float, int, int] = (-1.0, 0, 0)
    limit = math.cos(math.radians(STRAIGHT_TURN_DEG))
    for i in range(len(flat)):
        head, length, j = _unit(*flat[i][:2]), 0.0, i
        while j < i + len(flat):  # may run on over the loop's first point
            a, b, _ = flat[j % len(flat)]
            u = _unit(a, b)
            if u[0] * head[0] + u[1] * head[1] < limit:
                break
            length += math.dist(a, b)
            j += 1
        if length > best_run[0] + 1e-6:
            best_run = (length, i, j)
    left = best_run[0] / 2
    for k in range(best_run[1], best_run[2]):
        a, b, width = flat[k % len(flat)]
        seg = math.dist(a, b)
        if left <= seg:
            u = _unit(a, b)
            return (a[0] + u[0] * left, a[1] + u[1] * left), u, width
        left -= seg
    a, b, width = flat[best_run[1]]
    return a, _unit(a, b), width


def _mapped_starts(
    loop: Loop, by_id: dict[str, RoadEdge], data: OsmData, proj: Projector
) -> list[tuple[float, float]]:
    """Nodes on the loop mapped as its start, finish or timing line. A way may also hold a road
    onto the loop: a node nearer such a piece than the loop is not the loop's."""
    nodes = {
        n
        for eid, _ in loop.steps
        if by_id[eid].osm_way_id in data.ways
        for n in data.ways[by_id[eid].osm_way_id].nodes
        if n in data.nodes
    }
    on_loop = {eid for eid, _ in loop.steps}
    found = []
    for nid in sorted(nodes):
        node = data.nodes[nid]
        words = " ".join(
            (node.tags.get("name", ""), node.tags.get("raceway", "").replace("_", " "))
        )
        if START_NAME.search(words):
            at = proj.to_local(node.lat, node.lon)
            ways = {w.id for w in data.ways.values() if nid in w.nodes}
            away: dict[bool, float] = {True: math.inf, False: math.inf}
            for e in by_id.values():
                if e.osm_way_id in ways:
                    for a, b in itertools.pairwise(_driven(e, True)):
                        away[e.id in on_loop] = min(away[e.id in on_loop], _onto(at, a, b)[1])
            if away[True] <= away[False] + 1e-6:
                found.append(at)
    return found


def _pit_exits(loop: Loop, by_id: dict[str, RoadEdge], data: OsmData) -> list[tuple[float, float]]:
    """Where pit lanes come back onto the loop, the longest pit lane's first."""
    on_loop = {eid for eid, _ in loop.steps}
    loop_nodes = {n for eid in on_loop for n in (by_id[eid].from_node, by_id[eid].to_node)}
    pits = {eid: e for eid, e in by_id.items() if eid not in on_loop and _is_pit(e, data)}
    exits = []
    for eid, e in pits.items():
        if e.to_node not in loop_nodes:
            continue
        # The whole lane, back to where it left the loop.
        length, at, seen = 0.0, e, set()
        while at is not None and at.id not in seen:
            seen.add(at.id)
            length += at.length_m
            start = at.from_node
            if start in loop_nodes:
                break
            at = next((p for _, p in sorted(pits.items()) if p.to_node == start), None)
        x, _, z = e.polyline[-1]
        exits.append((-length, eid, (x, z)))
    return [point for _, _, point in sorted(exits)]


def _is_pit(e: RoadEdge, data: OsmData) -> bool:
    return bool(PIT_NAME.search(e.name or "")) or _is_pit_lane(e, data)


def _is_pit_lane(e: RoadEdge, data: OsmData) -> bool:
    """Tagged or named as the lane itself: "Pit Straight" is a piece of the track."""
    way = data.ways.get(e.osm_way_id)
    tags = way.tags if way else {}
    values = (tags.get("raceway"), tags.get("service"))
    return bool(PIT_LANE_NAME.search(e.name or "")) or any(v in PIT_VALUES for v in values)


def _driven(e: RoadEdge, forward: bool) -> list[tuple[float, float]]:
    points = [(p[0], p[2]) for p in e.polyline]
    return points if forward else points[::-1]


def _heading(points: list[tuple[float, float]], at_end: bool) -> tuple[float, float]:
    return _unit(points[-2], points[-1]) if at_end else _unit(points[0], points[1])


def _unit(a: tuple[float, float], b: tuple[float, float]) -> tuple[float, float]:
    d = math.dist(a, b)
    return ((b[0] - a[0]) / d, (b[1] - a[1]) / d) if d > 0 else (0.0, 1.0)


def _onto(p: tuple, a: tuple, b: tuple) -> tuple[tuple[float, float], float]:
    """The point of segment a-b nearest p, and its distance."""
    u, d = _unit(a, b), math.dist(a, b)
    t = min(max((p[0] - a[0]) * u[0] + (p[1] - a[1]) * u[1], 0.0), d)
    at = (a[0] + u[0] * t, a[1] + u[1] * t)
    return at, math.dist(p, at)


def _slug(name: str) -> str:
    plain = unicodedata.normalize("NFKD", name).encode("ascii", "ignore").decode()
    return re.sub(r"[^a-z0-9]+", "-", plain.lower()).strip("-") or "race-track"
