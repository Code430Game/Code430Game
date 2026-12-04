"""Dig underpasses: a covered pedestrian way that joins open ways gets a floor below whatever
covers it (the carved terrain, any ground road over it), the joined ways ramp down to that
floor, and the way is exported with a `tunnel` profile the game builds a passage from.
A covered way with nothing modelled above it is uncovered and drawn like any path.
Runs after pedestrian heights and before the terrain is flattened to the ways. The roof
limit comes from the intersection of the complete mitred roof ribbon with surface
triangles, so neither an off-centre crossing nor a dip between samples can be missed."""

from __future__ import annotations

import logging
import math
from collections.abc import Callable
from dataclasses import dataclass
from itertools import pairwise

import shapely
from shapely.geometry import Polygon

from osm_import.graph import PedestrianWay, Point, RoadGraph
from osm_import.junctions import build_all as build_junctions

log = logging.getLogger("osm_import")

CLEARANCE_M = 3.4  # floor to the highest cover point
CEILING_SLAB_M = 0.3  # the ceiling sits this far below the cover
MIN_COVER_M = 1.5  # less than this above the joined ends: nothing to dig under
RAMP_GRADE = 0.15  # approaches on paths
STEPS_GRADE = 0.6  # approaches on stairs
MAX_LENGTH_M = 80.0
JOIN_TOL_M = 1.0
JOIN_HEIGHT_TOL_M = 0.15  # a curb-height difference still describes the same walk
MAX_WALK_GRADE = 0.25
ROAD_REACH_M = 1.0  # a road covers the way within half its width plus this
TERRAIN_MARGIN_M = 1.0  # terrain follows ramps within half width + this, blending beyond
TUNNEL_MARGIN_M = 4.0  # under a tunnel the terrain is at the floor within half width + this
# with no blend: the game cuts that strip out of the terrain mesh and hides the edge in the walls
ROOF_OVERLAP_M = 4.0  # beyond that cut, over the terrain grid edge (UnderpassBuilder)
ROOF_GAP_M = 0.10  # below the covering surface, including export rounding and mesh lifts
FOOTPRINT_PAD_M = 0.05  # allow for XZ rounding and float32 mesh vertices
MITER_LIMIT = 2.0  # RoadGeometry.miter_normals
KINDS = ("footway", "path", "cycleway", "pedestrian")

Sampler = Callable[[float, float], float]
Approach = tuple[PedestrianWay, int, Point]
Approaches = list[tuple[int, list[Approach]]]


@dataclass
class _Surface:
    footprint: Polygon
    origin: Point
    slope_x: float
    slope_z: float
    source: str

    def height(self, x: float, z: float) -> float:
        """Evaluate the pavement plane at a point of overlap."""
        return (
            self.origin[1]
            + (x - self.origin[0]) * self.slope_x
            + (z - self.origin[2]) * self.slope_z
        )


def dig_underpasses(
    graph: RoadGraph, sample: Sampler, max_walk_grade: float = MAX_WALK_GRADE
) -> dict[str, int]:
    """Shape qualifying covered ways and their approaches in place and return counts."""
    roads = _ground_road_segments(graph)
    open_ends: list[Approach] = []
    for w in graph.pedestrian:
        if not w.covered and len(w.polyline) >= 2:
            open_ends.append((w, 0, w.polyline[-1]))
            open_ends.append((w, -1, w.polyline[0]))
    stats = {"tunnels": 0, "uncovered": 0}
    tunnels: list[tuple[PedestrianWay, Approaches]] = []
    for w in graph.pedestrian:
        if not w.covered or w.kind not in KINDS or len(w.polyline) < 2:
            continue
        if _length(w.polyline) > MAX_LENGTH_M:
            continue
        joins = [
            (
                idx,
                [j for j in open_ends if _dist(j[0].polyline[j[1]], w.polyline[idx]) <= JOIN_TOL_M],
            )
            for idx in (0, -1)
        ]
        if not any(js for _idx, js in joins):
            continue
        end_y = min(jw.polyline[jidx][1] for _, ends in joins for jw, jidx, _far in ends)
        samples = _samples(w.polyline)
        road_cover = [_road_cover(p, roads) for p in samples]
        terrain_cover = [sample(p[0], p[2]) for p in samples]
        cover = max(max(r, t) for r, t in zip(road_cover, terrain_cover, strict=True))
        under_road = any(r > -math.inf for r in road_cover)
        if not under_road and max(terrain_cover) - end_y < MIN_COVER_M:
            w.covered = False
            w.profile = ""
            w.margin_m = TERRAIN_MARGIN_M
            for idx, js in joins:
                for jw, jidx, _far in js:
                    _ramp(jw, jidx, w.polyline[idx][1])
            stats["uncovered"] += 1
            continue
        floor = min(end_y, cover - CLEARANCE_M)
        w.polyline = [(p[0], floor, p[2]) for p in w.polyline]
        w.profile = "tunnel"
        w.top = [floor + CLEARANCE_M - CEILING_SLAB_M] * len(w.polyline)
        w.margin_m = TUNNEL_MARGIN_M
        w.shoulder_m = 0.0
        for _idx, js in joins:
            for jw, jidx, _far in js:
                _ramp(jw, jidx, floor)
        stats["tunnels"] += 1
        tunnels.append((w, joins))
    if tunnels:
        _limit_roofs(graph, tunnels, max_walk_grade)
    log.info(
        "underpasses: %d tunnels, %d covered ways opened", stats["tunnels"], stats["uncovered"]
    )
    return stats


def _limit_roofs(
    graph: RoadGraph, tunnels: list[tuple[PedestrianWay, Approaches]], max_walk_grade: float
) -> None:
    """Keep the roof below every covering ribbon, sinking the floor by the same amount."""
    surfaces = _surfaces(graph)
    footprints = shapely.STRtree([surface.footprint for surface in surfaces])
    walks: dict[tuple[float, float], list[float]] = {}
    for walk in graph.pedestrian:
        if not walk.covered and not walk.profile:
            for x, y, z in walk.polyline:
                walks.setdefault((x, z), []).append(y)
    for way, joins in tunnels:
        floor = way.polyline[0][1]
        cover: dict[str, tuple[float, float]] = {}
        half = way.width_m / 2.0 + TUNNEL_MARGIN_M + ROOF_OVERLAP_M
        for triangle in _ribbon(way.polyline, [half] * len(way.polyline)):
            roof = Polygon([(x, z) for x, _, z in triangle]).buffer(FOOTPRINT_PAD_M)
            for index in footprints.query(roof, predicate="intersects"):
                surface = surfaces[index]
                overlap = roof.intersection(surface.footprint)
                heights = [surface.height(x, z) for x, z in shapely.get_coordinates(overlap)]
                if heights:
                    low, high = cover.get(surface.source, (math.inf, -math.inf))
                    cover[surface.source] = min(low, min(heights)), max(high, max(heights))
        # Classify the whole overlap before taking its low point. A sloping ribbon
        # can cross the original floor, even with a lower layer tag on its way.
        top, cover_id = min(
            ((low - ROOF_GAP_M, source) for source, (low, high) in cover.items() if high > floor),
            default=(math.inf, ""),
        )
        roof_lowered = top < way.top[0]
        if roof_lowered:
            floor = top - (CLEARANCE_M - CEILING_SLAB_M)
            log.info(
                "underpass %s: roof lowered %.2f m under %s", way.id, way.top[0] - top, cover_id
            )
            way.top = [top] * len(way.polyline)
            way.polyline = [(x, floor, z) for x, _, z in way.polyline]
        for _, ends in joins:
            for approach, index, far in ends:
                if roof_lowered:
                    _ramp(approach, index, floor)
                heights = walks.get(far[::2], [])
                if not heights:
                    continue
                shared_y = min(heights, key=lambda y: (abs(y - far[1]), y))
                revised_y = approach.polyline[0 if index == -1 else -1][1]
                if (
                    abs(shared_y - far[1]) <= JOIN_HEIGHT_TOL_M
                    and revised_y < shared_y
                    and (roof_lowered or revised_y < far[1])
                ):
                    _meet_walk(approach, index, shared_y, max_walk_grade)
                    graph.approach_walk_contacts.add((far[0], shared_y, far[2]))


def _meet_walk(way: PedestrianWay, portal: int, walk_y: float, max_grade: float) -> None:
    """Use the full run between the passage and adjoining walk, with steps for a steep rise."""
    points = way.polyline
    distances = [0.0]
    for a, b in pairwise(points):
        distances.append(distances[-1] + _dist(a, b))
    length = distances[-1]
    if length <= 0.0:
        return
    start_y, end_y = (walk_y, points[-1][1]) if portal == -1 else (points[0][1], walk_y)
    grade = abs(end_y - start_y) / length
    if grade > max_grade:
        way.kind = "steps"
        way.road_class = "steps"
    way.polyline = [
        (x, start_y + (end_y - start_y) * d / length, z)
        for (x, _, z), d in zip(points, distances, strict=True)
    ]
    way.polyline[-1] = (points[-1][0], end_y, points[-1][2])
    log.info(
        "underpass approach %s: meets walk at %.3f m as %s (%.1f%%)",
        way.id,
        walk_y,
        way.kind,
        grade * 100,
    )


def _surfaces(graph: RoadGraph) -> list[_Surface]:
    """Index graded ribbons and junctions that can cover a passage."""
    surfaces: list[_Surface] = []

    def add(triangle: tuple[Point, Point, Point], source: str) -> None:
        a, b, c = triangle
        ux, uy, uz = (b[k] - a[k] for k in range(3))
        vx, vy, vz = (c[k] - a[k] for k in range(3))
        det = ux * vz - uz * vx
        if abs(det) < 1e-9:
            return
        surfaces.append(
            _Surface(
                Polygon([(x, z) for x, _, z in triangle]),
                a,
                (uy * vz - vy * uz) / det,
                (ux * vy - vx * uy) / det,
                source,
            )
        )

    for edge in graph.edges.values():
        for triangle in _ribbon(edge.polyline, [edge.width_m / 2.0] * len(edge.polyline)):
            add(triangle, edge.id)
    for gore in graph.gores:
        for triangle in _ribbon(gore.points, gore.left_m):
            add(triangle, gore.source)
    for walk in graph.pedestrian:
        # The dug approaches share the passage's floor and cannot cover it at the mouth.
        if walk.covered or walk.profile in ("tunnel", "trench"):
            continue
        for triangle in _ribbon(walk.polyline, [walk.width_m / 2.0] * len(walk.polyline)):
            add(triangle, walk.id)
    for junction in build_junctions(graph).values():
        points = [(x, y, z) for (x, z), y in zip(junction.polygon, junction.heights, strict=True)]
        # Cover classification and the roof limit use the overlap with both meshes.
        for a, b, c in junction.triangles():
            add((points[a], points[b], points[c]), junction.node_id)
        for a, b in junction.fan_edges():
            add((junction.centre, points[a], points[b]), junction.node_id)
    return surfaces


def _ribbon(points: list[Point], half_widths: list[float]) -> list[tuple[Point, Point, Point]]:
    """Mitred XZ ribbon with the same quad diagonals as the game's upward mesh."""
    if len(points) < 2:
        return []
    normals = []
    for a, b in pairwise(points):
        dx, dz = b[0] - a[0], b[2] - a[2]
        length = math.hypot(dx, dz)
        normals.append((-dz / length, dx / length) if length else (0.0, 1.0))
    left, right = [], []
    for i, ((x, y, z), half) in enumerate(zip(points, half_widths, strict=True)):
        nx, nz = normals[min(i, len(normals) - 1)]
        px, pz = normals[max(0, i - 1)]
        mx, mz = nx + px, nz + pz
        length = math.hypot(mx, mz)
        if length * length < 1e-9:
            mx, mz = nx * half, nz * half
        else:
            scale = half / max((mx * nx + mz * nz) / length, 1.0 / MITER_LIMIT) / length
            mx, mz = mx * scale, mz * scale
        left.append((x + mx, y, z + mz))
        right.append((x - mx, y, z - mz))
    triangles = []
    for i in range(len(points) - 1):
        triangles.extend(((right[i], right[i + 1], left[i]), (left[i], right[i + 1], left[i + 1])))
    return triangles


def _ramp(way: PedestrianWay, end_idx: int, floor: float) -> None:
    """Re-profiles `way` from the end at `end_idx` so it meets `floor` there and climbs back
    to its own heights at the ramp grade, inserting a vertex where the ramp tops out when the
    first segment is longer than the ramp."""
    pts = list(way.polyline)
    if end_idx == -1:
        pts.reverse()
    grade = STEPS_GRADE if way.kind == "steps" else RAMP_GRADE
    rise = pts[0][1] - floor
    if rise > 0.0:
        ramp_len = rise / grade
        first = _dist(pts[0], pts[1])
        if first > ramp_len + 1.0:
            t = ramp_len / first
            a, b = pts[0], pts[1]
            pts.insert(
                1, (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t)
            )
    s = 0.0
    out = []
    for i, p in enumerate(pts):
        if i > 0:
            s += _dist(pts[i - 1], p)
        out.append((p[0], min(p[1], floor + grade * s), p[2]))
    if end_idx == -1:
        out.reverse()
    way.polyline = out
    way.profile = way.profile or "trench"
    way.margin_m = TERRAIN_MARGIN_M


def _ground_road_segments(graph: RoadGraph) -> list[tuple]:
    out = []
    for eid in sorted(graph.edges):
        e = graph.edges[eid]
        if e.tunnel or e.bridge:
            continue
        for i in range(len(e.polyline) - 1):
            a, b = e.polyline[i], e.polyline[i + 1]
            out.append((a[0], a[2], b[0], b[2], a[1], b[1], e.width_m / 2.0 + ROAD_REACH_M))
    return out


def _road_cover(p: tuple, roads: list[tuple]) -> float:
    best = -math.inf
    for ax, az, bx, bz, ay, by, reach in roads:
        dx, dz = bx - ax, bz - az
        l2 = dx * dx + dz * dz
        if l2 < 1e-9:
            continue
        t = max(0.0, min(1.0, ((p[0] - ax) * dx + (p[2] - az) * dz) / l2))
        if math.hypot(p[0] - (ax + t * dx), p[2] - (az + t * dz)) <= reach:
            best = max(best, ay + (by - ay) * t)
    return best


def _samples(pl: list, step: float = 2.0) -> list:
    """The polyline's vertices plus points every `step` metres along it, so a road crossing
    between two vertices is still seen."""
    out = [pl[0]]
    for i in range(len(pl) - 1):
        a, b = pl[i], pl[i + 1]
        n = max(1, int(_dist(a, b) / step))
        for k in range(1, n + 1):
            t = k / n
            out.append(
                (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t)
            )
    return out


def _dist(a: tuple, b: tuple) -> float:
    return math.hypot(a[0] - b[0], a[2] - b[2])


def _length(pl: list) -> float:
    return sum(_dist(pl[i], pl[i + 1]) for i in range(len(pl) - 1))
