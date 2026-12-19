"""Place entrances after house hints, storefronts and garages have been built.

A door mapped in OpenStreetMap (`entrance=*` on a node on the footprint's outline) wins over
every inferred placement; only a hand override beats it. Buildings with no mapped door fall
back to the house hint, then the widest storefront, then the wall facing the nearest street.

Measure wall spans on the exported outer ring. Garage cuts take precedence over doors,
which take precedence over storefront bays. Keep the uncovered parts of a lower-priority
span so the whole opening remains reserved for the facade pass.
"""

from __future__ import annotations

import logging
import math
from collections import defaultdict
from collections.abc import Iterator
from dataclasses import dataclass

from shapely import STRtree, get_parts, union_all
from shapely.geometry import LineString, Point, Polygon
from shapely.ops import nearest_points

from osm_import.buildings import COORD_DECIMALS, BuildingsResult
from osm_import.garages import DEFAULTS as GARAGE_DEFAULTS
from osm_import.garages import Garage
from osm_import.graph import RoadGraph
from osm_import.houses import FACING_MIN_COS, PARTY_GAP_M, party_walls
from osm_import.osm_data import BBox
from osm_import.storefronts import Bay

log = logging.getLogger(__name__)

STREET_REACH_M = 30.0
EXTENDED_STREET_REACH_M = 80.0
OPTIONAL_ENTRANCE_KINDS = {"garage", "garages", "shed", "roof", "carport"}
SERVICE_ROAD_CLASSES = {"service", "parking"}
FALLBACK_MAX_SHARED = 0.9
CORNER_CLEARANCE_M = 1.0
ENTRANCE_HALF_M = 0.6
PLACEMENT_DECIMALS = 6
PLACEMENT_SCALE = 10**PLACEMENT_DECIMALS
KINDS = ("garage_portal", "entrance", "storefront")  # in order of precedence
SOURCES = ("osm", "house_hint", "storefront", "street", "override")
# A mapped door this close to a wall is on it (OSM doors are vertices of the outline, but
# some are drawn a little off it).
OSM_SNAP_M = 1.5
# Which mapped doors can be a building's main entrance, best first. Others (emergency,
# exit, staircase, garage, service, no) are not the door a player walks in by.
OSM_ENTRANCE_RANK = {"main": 0, "yes": 1, "home": 1, "shop": 1, "secondary": 2}
Span = tuple[int, float, float, str]


@dataclass(frozen=True)
class MappedDoor:
    """An `entrance=*` node from OpenStreetMap, in local metres."""

    osm_id: int
    x: float
    z: float
    kind: str


def entrances_query(bbox: BBox) -> str:
    """Every node tagged `entrance` in the bbox, with its tags."""
    return f'[out:json][timeout:180];node["entrance"]({bbox.overpass()});out body;'


def mapped_doors(payload: dict, proj) -> list[MappedDoor]:
    """The usable mapped doors in an Overpass payload, in local metres, sorted by OSM id."""
    doors = []
    for el in payload.get("elements", []):
        kind = (el.get("tags") or {}).get("entrance", "")
        if el.get("type") != "node" or kind not in OSM_ENTRANCE_RANK:
            continue
        x, z = proj.to_local(el["lat"], el["lon"])
        doors.append(MappedDoor(int(el["id"]), x, z, kind))
    return sorted(doors, key=lambda d: d.osm_id)


def _osm_entrance(
    walls: list[LineString],
    doors: list[MappedDoor],
    portals: list[Span],
    shared,
) -> tuple[int, float, MappedDoor] | None:
    """The best mapped door that lands on an outside wall with room for it, or None.

    Each door snaps to its nearest wall. A door on a shared wall or in a garage opening is
    skipped; one too close to a corner slides along the wall until it fits.
    """
    best = None
    for door in doors:
        p = Point(door.x, door.z)
        edge = min(range(len(walls)), key=lambda i: (walls[i].distance(p), i))
        wall = walls[edge]
        if wall.distance(p) > OSM_SNAP_M or wall.length < 2 * ENTRANCE_HALF_M:
            continue
        offset = min(max(wall.project(p), ENTRANCE_HALF_M), wall.length - ENTRANCE_HALF_M)
        blocked = [(lo, hi) for i, lo, hi, _ in portals if i == edge]
        blocked += _shared_spans(wall, shared)
        if not _door_fits(wall.length, offset, blocked):
            continue
        score = (OSM_ENTRANCE_RANK[door.kind], door.osm_id)
        if best is None or score < best[0]:
            best = (score, edge, offset, door)
    return best[1:] if best is not None else None


def _nearest_class(point: Point, streets: list[tuple[LineString, str]]) -> str:
    if not streets:
        return ""
    return min(streets, key=lambda s: (s[0].distance(point), s[1]))[1]


def _street_indexes(graph: RoadGraph) -> list[tuple[STRtree, list[str]]]:
    roads = []
    service = []
    for edge in graph.edges.values():
        if edge.bridge or edge.tunnel or edge.layer < 0:
            continue
        group = service if edge.road_class in SERVICE_ROAD_CLASSES else roads
        group.append((edge.polyline, edge.road_class))
    walks = [
        (w.polyline, w.kind)
        for w in graph.pedestrian
        if w.kind in ("footway", "pedestrian") and not w.covered and w.layer == 0
    ]
    indexes = []
    for ways in (roads, service, walks):
        lines = []
        classes = []
        for points, road_class in ways:
            if len(points) >= 2:
                lines.append(LineString([(x, z) for x, _, z in points]))
                classes.append(road_class)
        indexes.append((STRtree(lines), classes))
    return indexes


def _garage_corridors(garages: list[Garage]) -> dict[str, list[Polygon]]:
    """Use the same ramp corridor as GarageBuilder.facade_openings."""
    corridors = defaultdict(list)
    for garage in garages:
        for entrance in garage.entrances:
            if entrance.facade is None or len(entrance.ramp) < 2:
                continue
            (x, _, z), (ex, _, ez) = [
                tuple(round(v, COORD_DECIMALS) for v in p) for p in entrance.ramp[:2]
            ]
            length = math.hypot(ex - x, ez - z)
            if length == 0:
                continue
            approach = GARAGE_DEFAULTS["facade_reach_m"] / length
            start = (x - (ex - x) * approach, z - (ez - z) * approach)
            corridor = LineString([start, (ex, ez)]).buffer(
                GARAGE_DEFAULTS["ramp_width_m"] / 2, cap_style="flat"
            )
            corridors[entrance.facade].append(corridor)
    return corridors


def _gaps(
    lo: float, hi: float, blocked: list[tuple[float, float]]
) -> Iterator[tuple[float, float]]:
    """Yield the portions of a span outside already reserved intervals."""
    for start, end in sorted(blocked):
        if end <= lo or start >= hi:
            continue
        if lo < start:
            yield lo, start
        lo = max(lo, end)
    if lo < hi:
        yield lo, hi


def _reserve(spans: list[Span]) -> tuple[list[Span], int]:
    accepted: dict[int, list[Span]] = defaultdict(list)
    conflicts = 0
    for edge, lo, hi, kind in sorted(spans, key=lambda s: (KINDS.index(s[3]), s)):
        if lo >= hi:
            continue
        pieces = list(_gaps(lo, hi, [(s[1], s[2]) for s in accepted[edge]]))
        conflicts += pieces != [(lo, hi)]
        accepted[edge].extend((edge, a, b, kind) for a, b in pieces)
    return sorted(s for spans in accepted.values() for s in spans), conflicts


def _normal(wall: LineString, ccw: bool) -> tuple[float, float]:
    (ax, az), (bx, bz) = wall.coords
    sign = 1 if ccw else -1
    return sign * (bz - az) / wall.length, sign * (ax - bx) / wall.length


def _portal_spans(walls: list[LineString], corridors: list[Polygon]) -> list[Span]:
    spans = []
    for corridor in corridors:
        for edge, wall in enumerate(walls):
            cut = wall.intersection(corridor)
            if cut.length > 0:
                lo, hi = sorted(wall.project(Point(p)) for p in cut.coords)
                spans.append((edge, lo, hi, "garage_portal"))
    return spans


def _storefront_spans(
    outer: list[tuple[float, float]], walls: list[LineString], bays: list[Bay]
) -> list[Span]:
    # Storefront faces may run backwards. Match the original vertices to recover the ring
    # index and reverse the bay offsets on those faces.
    edges = {(a, outer[(i + 1) % len(outer)]): i for i, a in enumerate(outer)}
    spans = []
    for bay in bays:
        a, c = bay.face.a, bay.face.b
        if (a, c) in edges:
            edge, t0, t1 = edges[a, c], bay.t0, bay.t1
        else:
            edge, t0, t1 = edges[c, a], 1 - bay.t1, 1 - bay.t0
        length = walls[edge].length
        if length > 0:
            spans.append((edge, t0 * length, t1 * length, "storefront"))
    return spans


def _shared_spans(wall: LineString, shared) -> list[tuple[float, float]]:
    """The stretches of a wall that run along a neighbouring footprint."""
    spans = []
    for part in get_parts(wall.intersection(shared)):
        if part.length > 0:
            start, end = sorted(wall.project(Point(p)) for p in part.coords)
            spans.append((start, end))
    return spans


def _door_fits(length: float, offset: float, blocked: list[tuple[float, float]]) -> bool:
    """Whether the whole door interval lies on the wall and clear of the blocked spans."""
    lo, hi = offset - ENTRANCE_HALF_M, offset + ENTRANCE_HALF_M
    return 0 <= lo and hi <= length and all(hi <= start or lo >= end for start, end in blocked)


def _storefront_entrance(walls: list[LineString], shops: list[Span], portals: list[Span]):
    """The centre of the widest bay stretch clear of garage portals, or None."""
    for edge, lo, hi, _ in sorted(shops, key=lambda s: (s[1] - s[2], s[0], s[1])):
        blocked = [(a, b) for i, a, b, _ in portals if i == edge]
        stretches = [g for g in _gaps(lo, hi, blocked) if g[1] - g[0] >= 2 * ENTRANCE_HALF_M]
        if stretches:
            a, b = max(stretches, key=lambda g: (g[1] - g[0], -g[0]))
            offset = (a + b) / 2
            if _door_fits(walls[edge].length, offset, blocked):
                return edge, offset
    return None


def _street_entrance(
    walls: list[LineString],
    ccw: bool,
    party: set[int],
    portals: list[Span],
    streets: list[tuple[LineString, str]],
    neighbours: list[Polygon],
    reach: float,
    extended: bool,
) -> tuple[int, float, str] | None:
    shared = union_all([polygon.buffer(PARTY_GAP_M) for polygon in neighbours])
    facing = None
    closest = None
    fallback = None
    for edge, wall in enumerate(walls):
        length = wall.length
        if length < 2 * CORNER_CLEARANCE_M or (edge in party and not extended):
            continue
        overlap = wall.intersection(shared)
        if edge in party and overlap.length >= FALLBACK_MAX_SHARED * length:
            continue
        blocked = [(lo, hi) for i, lo, hi, _ in portals if i == edge]
        blocked += _shared_spans(wall, shared)
        stretches = []
        for lo, hi in _gaps(0, length, blocked):
            first = max(lo + ENTRANCE_HALF_M, CORNER_CLEARANCE_M)
            last = min(hi - ENTRANCE_HALF_M, length - CORNER_CLEARANCE_M)
            if first <= last:
                centre = min(last, max(first, (lo + hi) / 2))
                stretches.append((hi - lo, centre))
        if not stretches:
            continue
        width, offset = max(stretches, key=lambda s: s[0])
        if edge in party:
            # There may still be room at the end of a mostly shared wall, e.g. a terrace end.
            score = (-length, overlap.length / length, edge, offset, "")
            if fallback is None or score < fallback:
                fallback = score
            continue
        nx, nz = _normal(wall, ccw)
        for street, road_class in streets:
            a, b = nearest_points(wall, street)
            distance = a.distance(b)
            if distance > reach:
                continue
            score = (distance, -width, edge, offset, road_class)
            if extended and (closest is None or score < closest):
                closest = score
            if (
                distance > 0
                and (b.x - a.x) * nx + (b.y - a.y) * nz >= FACING_MIN_COS * distance
                and (facing is None or score < facing)
            ):
                facing = score
    best = facing or closest or fallback
    return best[2:] if best is not None else None


def build_entrances(
    buildings: BuildingsResult,
    graph: RoadGraph,
    bays: list[Bay],
    garages: list[Garage],
    overrides: dict,
    doors: list[MappedDoor] | None = None,
) -> dict:
    """Set each building's optional entrance and reserved wall spans and return report counts."""
    street_indexes = _street_indexes(graph)
    doors = doors or []
    door_index = STRtree([Point(d.x, d.z) for d in doors])
    corridors = _garage_corridors(garages)
    bays_by_building = defaultdict(list)
    for bay in bays:
        bays_by_building[bay.face.building].append(bay)
    footprints = [Polygon(b.rings[0], b.rings[1:]) for b in buildings.buildings]
    neighbours = STRtree(footprints)
    by_source = dict.fromkeys(SOURCES, 0)
    reserved = dict.fromkeys(KINDS, 0)
    conflicts = 0
    for idx, b in enumerate(buildings.buildings):
        outer = b.rings[0]
        ring = [(round(x, COORD_DECIMALS), round(z, COORD_DECIMALS)) for x, z in outer]
        walls = [LineString([a, ring[(i + 1) % len(ring)]]) for i, a in enumerate(ring)]
        ccw = Polygon(ring).exterior.is_ccw
        portals = _portal_spans(walls, corridors.get(b.id, []))
        shops = _storefront_spans(outer, walls, bays_by_building.get(b.id, []))

        placement = None
        point = None
        b.entrance_road_class = ""
        if b.id in overrides:
            override = overrides[b.id]
            edge, offset = int(override["edge"]), override["offset_m"]
            if not (0 <= edge < len(walls) and _door_fits(walls[edge].length, offset, [])):
                raise ValueError(
                    f"building entrance override for {b.id} leaves no room for the door on its wall"
                )
            placement = (edge, offset, "override")
        else:
            footprint = footprints[idx]
            extended = b.kind not in OPTIONAL_ENTRANCE_KINDS
            reach = EXTENDED_STREET_REACH_M if extended else STREET_REACH_M
            streets = []
            for tree, classes in street_indexes:
                near_streets = tree.query(footprint, predicate="dwithin", distance=reach)
                if len(near_streets):
                    streets = [(tree.geometries[i], classes[i]) for i in near_streets]
                    break
            near = [
                (j, footprints[j])
                for j in neighbours.query(footprint.buffer(PARTY_GAP_M))
                if j != idx
            ]
            candidates = [
                doors[i]
                for i in door_index.query(
                    footprint.exterior, predicate="dwithin", distance=OSM_SNAP_M
                )
            ]
            if candidates:
                shared = union_all([poly.buffer(PARTY_GAP_M) for _, poly in near])
                found = _osm_entrance(walls, candidates, portals, shared)
                if found is not None:
                    edge, offset, _ = found
                    placement = (edge, offset, "osm")
                    b.entrance_road_class = _nearest_class(walls[edge].interpolate(offset), streets)
            if streets and placement is None:
                if b.house and walls[b.house["front_edge"]].length > 0:
                    # The hint may sit on a shared wall when neighbours cover every side.
                    edge = b.house["front_edge"]
                    wall = walls[edge]
                    shared = union_all([poly.buffer(PARTY_GAP_M) for _, poly in near])
                    blocked = [(lo, hi) for i, lo, hi, _ in portals if i == edge]
                    blocked += _shared_spans(wall, shared)
                    offset = wall.project(Point(b.house["door"]))
                    if _door_fits(wall.length, offset, blocked):
                        point = b.house["door"]
                        placement = (edge, offset, "house_hint")
                        road = graph.edges.get(b.house.get("street"))
                        if road is not None:
                            b.entrance_road_class = road.road_class
                if placement is None and shops:
                    shop = _storefront_entrance(walls, shops, portals)
                    if shop is not None:
                        placement = (*shop, "storefront")
                if placement is None:
                    party, _ = party_walls(b, near)
                    street = _street_entrance(
                        walls,
                        ccw,
                        set(party),
                        portals,
                        streets,
                        [poly for _, poly in near],
                        reach,
                        extended,
                    )
                    if street is not None:
                        edge, offset, b.entrance_road_class = street
                        placement = (edge, offset, "street")

        spans = portals + shops
        b.entrance = None
        if placement is not None:
            edge, offset, source = placement
            wall = walls[edge]
            normal = _normal(wall, ccw)
            if point is None:
                point = [round(n, PLACEMENT_DECIMALS) for n in wall.interpolate(offset).coords[0]]
            b.entrance = {
                "point": point,
                "edge": edge,
                "outward": [round(n, PLACEMENT_DECIMALS) for n in normal],
                "source": source,
            }
            spans.append((edge, offset - ENTRANCE_HALF_M, offset + ENTRANCE_HALF_M, "entrance"))
            by_source[source] += 1

        # Keep the last quantized offset inside the wall even on diagonal edges.
        limits = [math.floor(wall.length * PLACEMENT_SCALE) / PLACEMENT_SCALE for wall in walls]
        spans = [
            (
                edge,
                min(limits[edge], round(lo, PLACEMENT_DECIMALS)),
                min(limits[edge], round(hi, PLACEMENT_DECIMALS)),
                kind,
            )
            for edge, lo, hi, kind in spans
        ]
        b.reserved, overlaps = _reserve(spans)
        conflicts += overlaps
        for _, _, _, kind in b.reserved:
            reserved[kind] += 1

    if conflicts:
        log.warning("building openings: trimmed or dropped %d overlapping spans", conflicts)
    with_entrance = sum(by_source.values())
    return {
        "with_entrance": with_entrance,
        "entrance_sources": by_source,
        "without_entrance": len(buildings.buildings) - with_entrance,
        "reserved_spans": reserved,
        "reserved_conflicts": conflicts,
    }
