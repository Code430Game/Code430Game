"""Yards around houses: front lawns, backyards, side yards, paths to the door, fence lines.

Approach: OSM has almost no parcels, so lots are drawn from the street in (update-yard-lots). Houses
that face the same way side by side make a row. A house's side lines stand halfway to its
neighbours in the row, square to the row, and its rear line in the middle of the block, halfway
between the two streets, so a row shares one rear line however unevenly its houses stand. Where two
rows meet at a block's corner the shorter one (the block's end) keeps shallow lots and the longer
row's lots stop against them, so no lot is a wedge. A row of attached
houses gets one lot as a whole, which is then divided at the party walls. A house no row rule fits (a triangular block, no
street, or its neighbours' lots leave it too little) gets the land closer to it than to any other house instead (a Voronoi diagram of points
sampled along the outlines). Land no
lot covers then goes to the house nearest it. A lot reaches at most LOT_REACH_M from its house. It is
minus everything that is not yard: roads with their sidewalks,
footpaths, driveways, other buildings, parking lots and water. The lot is split by the house's
front wall (from houses.py): the front lawn lies on the street side of that wall's line, the
backyard behind the house's rearmost point, and what is left beside the house is side yard
(wide on a corner lot). The path runs from the door straight out across the front lawn.
Fences follow the lines where two backyards meet, so they never cross a road, a driveway or a
path (those were cut out of every yard first) and never run between front lawns. The
frontage is the part of the front lawn's edge along the street, where a hedge can grow.
"""

from __future__ import annotations

import logging
from dataclasses import dataclass, field, replace
from itertools import pairwise

import shapely
from shapely import STRtree, make_valid
from shapely.geometry import (
    GeometryCollection,
    LineString,
    MultiLineString,
    MultiPoint,
    MultiPolygon,
    Point,
    Polygon,
)
from shapely.ops import linemerge, unary_union

from osm_import.buildings import BuildingsResult
from osm_import.graph import RoadGraph
from osm_import.parking import ParkingResult
from osm_import.water import WaterResult

log = logging.getLogger(__name__)

COORD_DECIMALS = 1  # 10 cm is plenty for lawns and fences, and keeps the file small
LOT_REACH_M = 30.0  # a lot reaches at most this far from its house
SAMPLE_M = 2.0  # spacing of the outline points the Voronoi diagram is built from
SIDEWALK_M = 2.0  # what a street takes beyond its carriageway (the generated sidewalk)
SERVICE_CLASSES = {"service", "parking"}  # driveways, lanes and aisles: no sidewalk
SQUARE_COS = 0.21  # a corner within about 12 degrees of a right angle counts as square
MIN_YARD_M2 = 4.0
MIN_FENCE_M = 1.0
SIMPLIFY_M = 0.1
# Overlays snap to this grid, so near-coincident Voronoi edges stay robust. House corners are whole
# centimetres, so a line halfway between two is on this grid, not midway between two of its steps,
# where the last bit of a sum (it differs from machine to machine) would pick the side.
GRID_M = 0.005
MIN_PATH_M = 0.9  # a shorter front lawn gets no path; lawns are often exactly 1 m deep
FENCE_SIMPLIFY_M = 1.0  # fences run straight between their bends, not along every Voronoi kink
ROW_COS = 0.94  # side by side houses facing within about 20 degrees are one row
ROW_SETBACK_M = 8.0  # and with front walls no further apart than this, front to back
ROW_GAP_M = 14.0  # and at most this far apart
SIDE_REACH_M = 6.0  # a lot reaches at most this far beside a house with no neighbour there
END_BACK_M = 10.0  # behind a house at a block's end (Ottawa's have about this; 22 m elsewhere)
BEHIND_COS = -0.7  # a house facing this much the other way is behind, not beside
STREET_OVER_M = 1.0  # a lot runs this far over its street's edge, for a bend; the road is cut out
# A yard under this share of the land within SIDE_REACH_M nearest the house is too small.
FAIR_SHARE = 0.4
FIRST_ROUNDS = 4  # how often short houses may choose their lots before the others
REAR_STEP_M = 8.0  # neighbours whose rear lines differ more than this keep the step
PARTY_GAP_M = 0.6  # houses this close side by side are one building (as in houses.py)
MIN_PARTY_M = 2.0  # and at least this much wall is shared
MIN_BACK_M = 3.0  # a rear line nearer than this to the house: no square lot fits
FRONTAGE_REACH_M = 0.5  # front-lawn edge this close to a street or sidewalk is frontage


@dataclass
class Yard:
    house: str  # building id
    front: list[Polygon] = field(default_factory=list)
    back: list[Polygon] = field(default_factory=list)
    side: list[Polygon] = field(default_factory=list)
    path: list[tuple[float, float]] = field(default_factory=list)  # door -> lawn edge, or []
    frontage: list[list[tuple[float, float]]] = field(default_factory=list)


@dataclass
class Fence:
    id: str
    houses: tuple[str, str]
    points: list[tuple[float, float]]


@dataclass
class YardsResult:
    yards: list[Yard] = field(default_factory=list)
    fences: list[Fence] = field(default_factory=list)
    by_distance: int = 0  # houses whose lot is the land nearest them, not a square one

    def counts(self) -> dict:
        return {
            "yards": len(self.yards),
            "with_front": sum(1 for y in self.yards if y.front),
            "with_back": sum(1 for y in self.yards if y.back),
            "back_square": sum(1 for y in self.yards for p in y.back if _is_square(p)),
            "back_angled": sum(1 for y in self.yards for p in y.back if not _is_square(p)),
            "lots_by_distance": self.by_distance,
            "with_path": sum(1 for y in self.yards if y.path),
            "fences": len(self.fences),
            "fence_km": round(sum(LineString(f.points).length for f in self.fences) / 1000.0, 2),
        }

    def to_dict(self) -> dict:
        def pt(p) -> list[float]:
            return [round(float(p[0]), COORD_DECIMALS), round(float(p[1]), COORD_DECIMALS)]

        def poly(p: Polygon) -> list[list[list[float]]]:
            p = shapely.geometry.polygon.orient(p, sign=1.0)
            return [[pt(c) for c in list(p.exterior.coords)[:-1]]] + [
                [pt(c) for c in list(r.coords)[:-1]] for r in p.interiors
            ]

        return {
            "schema_version": 0,
            "units": "metres, x east, z south; polygons are rings (outer first, then holes), not closed",
            "yards": [
                {
                    "house": y.house,
                    "front": [poly(p) for p in y.front],
                    "back": [poly(p) for p in y.back],
                    "side": [poly(p) for p in y.side],
                    "path": [pt(p) for p in y.path],
                    "frontage": [[pt(p) for p in line] for line in y.frontage],
                }
                for y in sorted(self.yards, key=lambda y: y.house)
            ],
            "fences": [
                {"id": f.id, "houses": list(f.houses), "points": [pt(p) for p in f.points]}
                for f in sorted(self.fences, key=lambda f: f.id)
            ],
        }


def _polygons(geom) -> list[Polygon]:
    if geom.is_empty:
        return []
    if isinstance(geom, Polygon):
        return [geom]
    if isinstance(geom, (MultiPolygon, GeometryCollection)):
        return [g for part in geom.geoms for g in _polygons(part)]
    return []


def _polygonal(geom):
    """The polygon parts of `geom` as one geometry. `make_valid` turns a degenerate outline (a
    sliver, a repeated point) into lines or a collection, and GEOS refuses an overlay that mixes
    those with polygons ("Overlay input is mixed-dimension"; Ottawa had them)."""
    return unary_union(_polygons(geom))


def _lines(geom) -> list[LineString]:
    if geom.is_empty:
        return []
    if isinstance(geom, LineString):
        return [geom]
    if isinstance(geom, (MultiLineString, GeometryCollection)):
        return [g for part in geom.geoms for g in _lines(part)]
    return []


def _samples(poly: Polygon) -> list[tuple[float, float]]:
    ring = poly.exterior
    n = max(int(ring.length / SAMPLE_M), 4)
    return [tuple(ring.interpolate(ring.length * k / n).coords[0]) for k in range(n)]


def _frame(ring, hint: dict) -> tuple[tuple[float, float], tuple[float, float]]:
    """(a point on the front wall, the outward unit normal of the front wall)."""
    a = ring[hint["front_edge"]]
    c = ring[(hint["front_edge"] + 1) % len(ring)]
    dx, dz = c[0] - a[0], c[1] - a[1]
    length = max((dx * dx + dz * dz) ** 0.5, 1e-6)
    return a, (dz / length, -dx / length)  # outward: rings are counter-clockwise in (x, z)


def _cells_union(cells: list[Polygon]):
    """Union of a house's Voronoi cells. A very regular grid of houses (the proving ground)
    gives near-degenerate cells that GEOS can't overlay; then each cell is grown by a hair."""
    try:
        return shapely.union_all([make_valid(c) for c in cells], grid_size=GRID_M)
    except shapely.errors.GEOSException:
        return shapely.union_all([c.buffer(GRID_M) for c in cells])


def _halfplane(origin: tuple[float, float], normal: tuple[float, float], offset: float) -> Polygon:
    """The side of the line {p: (p - origin) . normal = offset} that `normal` points to."""
    big = 10.0 * LOT_REACH_M
    nx, nz = normal
    tx, tz = -nz, nx
    ox, oz = origin[0] + nx * offset, origin[1] + nz * offset
    return Polygon(
        [
            (ox - tx * big, oz - tz * big),
            (ox + tx * big, oz + tz * big),
            (ox + tx * big + nx * big, oz + tz * big + nz * big),
            (ox - tx * big + nx * big, oz - tz * big + nz * big),
        ]
    )


@dataclass
class _Box:
    """A house in its own frame: `front` is a point on the front wall, `n` points to the street and
    `t` along the wall; the house spans lo..hi along t and 0..-depth along n."""

    front: tuple[float, float]
    n: tuple[float, float]
    t: tuple[float, float]
    lo: float
    hi: float
    depth: float
    street: float  # from the front wall to where the lot ends, just over the street's edge
    setback: float  # from the front wall to the street's edge

    def local(self, x: float, z: float) -> tuple[float, float]:
        """(along the front wall, out towards the street)."""
        dx, dz = x - self.front[0], z - self.front[1]
        return dx * self.t[0] + dz * self.t[1], dx * self.n[0] + dz * self.n[1]

    def world(self, along: float, out: float) -> tuple[float, float]:
        return (
            self.front[0] + self.t[0] * along + self.n[0] * out,
            self.front[1] + self.t[1] * along + self.n[1] * out,
        )


def _box(ring, hint: dict) -> _Box:
    a, n = _frame(ring, hint)
    street = min((hint.get("setback_m") or 0.0) + STREET_OVER_M, LOT_REACH_M)
    box = _Box(a, n, (-n[1], n[0]), 0.0, 0.0, 0.0, street, hint.get("setback_m") or 0.0)
    pts = [box.local(v[0], v[1]) for v in ring]
    box.lo, box.hi = min(p[0] for p in pts), max(p[0] for p in pts)
    box.depth = max(-min(p[1] for p in pts), 0.0)
    return box


def _groups(boxes: list[_Box | None], polys: list[Polygon]) -> list[list[int]]:
    """Houses that share a wall side by side and face the same way (a terrace, a semi), in order
    along the row; every other house alone. A group gets one lot, divided afterwards."""
    root = list(range(len(boxes)))

    def find(i: int) -> int:
        while root[i] != i:
            i = root[i]
        return i

    tree = STRtree(polys)
    for i, b in enumerate(boxes):
        if b is None or polys[i].is_empty:
            continue
        beside = polys[i].buffer(PARTY_GAP_M)
        for j in tree.query(beside):
            o = boxes[j]
            if j <= i or o is None or b.n[0] * o.n[0] + b.n[1] * o.n[1] < ROW_COS:
                continue
            if beside.intersection(polys[j]).area < PARTY_GAP_M * MIN_PARTY_M / 2.0:
                continue
            ends = [b.local(*o.world(v, 0.0))[0] for v in (o.lo, o.hi)]
            overlap = min(b.hi, max(ends)) - max(b.lo, min(ends))
            # Not one behind the other.
            if overlap < 0.5 * min(b.hi - b.lo, o.hi - o.lo):
                root[find(int(j))] = find(i)
    members: dict[int, list[int]] = {}
    for i in range(len(boxes)):
        members.setdefault(find(i), []).append(i)
    out = []
    for row in members.values():
        lead = boxes[row[0]]
        if len(row) > 1:
            row.sort(
                key=lambda i: lead.local(*boxes[i].world((boxes[i].lo + boxes[i].hi) / 2.0, 0.0))[0]
            )
        out.append(row)
    return out


def _group_box(row: list[int], boxes: list, houses: list) -> _Box | None:
    """One box round a whole row, in the frame of its widest house."""
    if len(row) == 1:
        return boxes[row[0]]
    wide = max(row, key=lambda i: (boxes[i].hi - boxes[i].lo, -i))
    box = replace(boxes[wide])
    pts = [box.local(v[0], v[1]) for i in row for v in houses[i].rings[0]]
    box.lo, box.hi = min(p[0] for p in pts), max(p[0] for p in pts)
    box.depth = max(-min(p[1] for p in pts), 0.0)
    return box


def _divide(lot, row: list[int], box: _Box, houses: list) -> list:
    """A row's lot cut at its party walls, square to the row: one piece per house."""
    spans = []
    for i in row:
        along = [box.local(v[0], v[1])[0] for v in houses[i].rings[0]]
        spans.append((min(along), max(along)))
    big = 10.0 * LOT_REACH_M
    cuts = [(a[1] + b[0]) / 2.0 for a, b in pairwise(spans)]
    edges = [box.lo - big, *cuts, box.hi + big]
    out = []
    for lo, hi in pairwise(edges):
        if hi <= lo:
            out.append(Polygon())
            continue
        strip = Polygon(
            [box.world(lo, big), box.world(lo, -big), box.world(hi, -big), box.world(hi, big)]
        )
        out.append(_polygonal(shapely.intersection(lot, strip, grid_size=GRID_M)))
    return out


def _side_lines(boxes: list[_Box | None], tree: STRtree) -> list[list[tuple | None]]:
    """Per house its two side lines [towards -t, towards +t]: (neighbour, point, direction), shared
    exactly with that neighbour, or None where the row ends. Only houses that are each other's
    nearest are neighbours."""
    near: list[list[tuple[float, int] | None]] = [[None, None] for _ in boxes]
    for i, b in enumerate(boxes):
        if b is None:
            continue
        mid = Point(b.world((b.lo + b.hi) / 2.0, -b.depth / 2.0))
        for j in tree.query(mid.buffer((b.hi - b.lo) / 2.0 + ROW_GAP_M)):
            o = boxes[j]
            if j == i or o is None or b.n[0] * o.n[0] + b.n[1] * o.n[1] < ROW_COS:
                continue
            p, q = b.local(*o.world(o.lo, 0.0)), b.local(*o.world(o.hi, 0.0))
            if abs((p[1] + q[1]) / 2.0) > ROW_SETBACK_M:
                continue
            centre = (p[0] + q[0]) / 2.0
            side = int(centre > (b.lo + b.hi) / 2.0)
            gap = min(p[0], q[0]) - b.hi if side else b.lo - max(p[0], q[0])
            if gap <= ROW_GAP_M and (near[i][side] is None or (gap, j) < near[i][side]):
                near[i][side] = (gap, int(j))
    out: list[list[tuple | None]] = [[None, None] for _ in boxes]
    for i, b in enumerate(boxes):
        if b is None or near[i][1] is None:
            continue
        j = near[i][1][1]
        if near[j][0] is None or near[j][0][1] != i:
            continue
        o = boxes[j]
        p, q = b.world(b.hi, 0.0), o.world(o.lo, 0.0)
        nx, nz = b.n[0] + o.n[0], b.n[1] + o.n[1]
        length = (nx * nx + nz * nz) ** 0.5
        line = ((p[0] + q[0]) / 2.0, (p[1] + q[1]) / 2.0), (nx / length, nz / length)
        out[i][1] = (j, *line)
        out[j][0] = (i, *line)
    return out


def _rows(sides: list[list[tuple | None]]) -> list[int]:
    """How many houses are in each house's row."""
    size = [0] * len(sides)
    for i, (left, _) in enumerate(sides):
        if left is not None or size[i]:
            continue
        row = [i]
        while sides[row[-1]][1] is not None and sides[row[-1]][1][0] not in row:
            row.append(sides[row[-1]][1][0])
        for j in row:
            size[j] = len(row)
    return [max(n, 1) for n in size]


def _back_room(
    i: int, boxes: list[_Box | None], polys: list[Polygon], tree: STRtree
) -> float | None:
    """How far behind its front wall the middle of the block is: half way between house `i`'s
    street and the street of the nearest house behind it that faces the other way. Measured from
    the streets, so houses set back unevenly still share one rear line. None: no house behind."""
    b = boxes[i]
    reach = b.depth + LOT_REACH_M
    best = None
    strip = Polygon(
        [
            b.world(b.lo, -b.depth),
            b.world(b.hi, -b.depth),
            b.world(b.hi, -2.0 * reach),
            b.world(b.lo, -2.0 * reach),
        ]
    )
    for j in tree.query(strip, predicate="intersects"):
        o = boxes[j]
        if j == i or o is None or b.n[0] * o.n[0] + b.n[1] * o.n[1] > BEHIND_COS:
            continue
        middle = strip.intersection(polys[j]).centroid
        if middle.is_empty:
            continue
        far = o.local(middle.x, middle.y)[1]
        gap = -b.local(middle.x, middle.y)[1] - far
        back = (gap + o.setback - b.setback) / 2.0
        best = back if best is None else min(best, back)
    return best


def _rear_lines(boxes: list, polys: list, tree: STRtree, sides: list) -> list[list[float]]:
    """Per house how far behind its front wall the rear line crosses its two side lines. Neighbours
    in a row meet at the same point, so the row's rear line has no steps; a house with none
    behind it takes its neighbours' line."""
    # From the street, which is what a row has in common.
    deep = [None if b is None else _back_room(i, boxes, polys, tree) for i, b in enumerate(boxes)]
    deep = [None if d is None else d + b.setback for d, b in zip(deep, boxes, strict=True)]
    # A house with none behind it takes its neighbours' line, and hands it on along the row.
    missing = [i for i, b in enumerate(boxes) if b is not None and deep[i] is None]
    while missing:
        known = {}
        for i in missing:
            near = [deep[s[0]] for s in sides[i] if s is not None and deep[s[0]] is not None]
            if near:
                known[i] = sum(near) / len(near)
        if not known:
            break
        for i, d in known.items():
            deep[i] = d
        missing = [i for i in missing if i not in known]
    for i in missing:
        deep[i] = LOT_REACH_M + boxes[i].depth + boxes[i].setback
    # Never deeper than a lot may reach.
    deep = [
        None if b is None else min(d, b.depth + LOT_REACH_M + b.setback)
        for d, b in zip(deep, boxes, strict=True)
    ]
    out = []
    for i, b in enumerate(boxes):
        ends = []
        for s in sides[i]:
            if b is None:
                break
            shared = s is not None and abs(deep[s[0]] - deep[i]) <= REAR_STEP_M
            ends.append((deep[i] + deep[s[0]]) / 2.0 - b.setback if shared else deep[i] - b.setback)
        out.append(ends)
    return out


def _square_lots(boxes: list, polys: list[Polygon], first: set[int]) -> list[Polygon | None]:
    """A square-cornered lot per house, not yet cut by roads and other obstacles, or None. The
    houses in `first` choose before the others, but only shallow lots."""
    tree = STRtree(polys)
    sides = _side_lines(boxes, tree)
    rows = _rows(sides)
    rear = _rear_lines(boxes, polys, tree, sides)
    lots: list[Polygon | None] = []
    crossing: list[list[int]] = []
    for i, b in enumerate(boxes):
        if b is None:
            lots.append(None)
            crossing.append([])
            continue
        backs = rear[i]
        around = polys[i].buffer(LOT_REACH_M)
        # Houses at right angles nearby: another row round the block's corner.
        cross = [
            int(j)
            for j in tree.query(around)
            if j != i
            and boxes[j] is not None
            and abs(b.n[0] * boxes[j].n[0] + b.n[1] * boxes[j].n[1]) < 0.7
        ]
        crossing.append(cross)
        if i in first or any(rows[j] > rows[i] for j in cross):
            backs = [min(back, b.depth + END_BACK_M) for back in backs]
        if min(backs) < b.depth + MIN_BACK_M:
            lots.append(None)
            continue
        # The side lines run from the street to the rear line: the row's own, or square to it.
        ends = []
        for side, edge in ((0, b.lo - SIDE_REACH_M), (1, b.hi + SIDE_REACH_M)):
            for out in (b.street, -backs[side]):
                if sides[i][side] is None:
                    ends.append(b.world(edge, out))
                    continue
                _, at, d = sides[i][side]
                along, o = b.local(*at)
                da, do = d[0] * b.t[0] + d[1] * b.t[1], d[0] * b.n[0] + d[1] * b.n[1]
                ends.append(b.world(along + (out - o) * da / do, out))
        lot = Polygon([ends[0], ends[2], ends[3], ends[1]])
        lots.append(lot if lot.is_valid and lot.area > polys[i].area else None)
    # Round a corner the shorter row keeps its lots (the shallow ones at a block's end) and the
    # longer row's stop against them; never over a house.
    order = sorted(
        (i for i, lot in enumerate(lots) if lot is not None),
        key=lambda i: (i not in first, rows[i], i),
    )
    out: list[Polygon | None] = [None] * len(lots)
    lot_tree = STRtree([lot if lot is not None else Polygon() for lot in lots])
    done: set[int] = set()
    for i in order:
        lot = lots[i]
        taken = [polys[int(j)] for j in tree.query(lot) if j != i]
        taken += [out[int(j)] for j in lot_tree.query(lot) if int(j) in done]
        if taken:
            lot = _polygonal(
                shapely.difference(
                    lot, shapely.union_all(taken, grid_size=GRID_M), grid_size=GRID_M
                )
            )
        done.add(i)
        out[i] = lot
    return out


def _share_out(boxes: list, polys: list, nearest: list, too_small) -> tuple[list, set[int]]:
    """(the lot of every house, the houses given the land nearest them). A house is short when its
    square lot is `too_small` (its neighbours' lots cover it: block corners, terraces at odd
    angles). Short houses first get to
    choose before the others; one still short gets the land nearest it, and the square lots
    around it give way."""

    def short(among, lots) -> set[int]:
        return {i for i in among if lots[i] is not None and too_small(i, lots[i])}

    everyone = range(len(polys))
    first: set[int] = set()
    lots = _square_lots(boxes, polys, first)
    lacking = short(everyone, lots)
    for _ in range(FIRST_ROUNDS):
        if not lacking - first:
            break
        again = _square_lots(boxes, polys, first | lacking)
        still = short(everyone, again)
        if len(still) >= len(lacking):
            break
        first, lots, lacking = first | lacking, again, still
    by_distance = {i for i in everyone if lots[i] is None}
    tree = STRtree(lots)  # an entry of None is never found
    changed = by_distance | lacking
    while changed:
        by_distance |= changed
        checked: set[int] = set()
        for i in sorted(changed):
            lots[i] = nearest[i]
            if nearest[i].is_empty:
                continue
            for j in tree.query(nearest[i], predicate="intersects"):
                if int(j) not in by_distance:
                    lots[j] = _polygonal(shapely.difference(lots[j], nearest[i], grid_size=GRID_M))
                    checked.add(int(j))
        changed = short(checked - by_distance, lots)
    return lots, by_distance


def _with_leftovers(lots: list, nearest: list) -> list:
    """The lots with the land no lot covers (corners, strips between two rear lines) given to the
    house nearest it, so a block is all yards."""
    tree = STRtree([lot if lot is not None else Polygon() for lot in lots])
    out = []
    for lot, near in zip(lots, nearest, strict=True):
        if lot is None or near.is_empty:
            out.append(lot)
            continue
        taken = shapely.union_all([lots[j] for j in tree.query(near)], grid_size=GRID_M)
        rest = _polygonal(shapely.difference(near, taken, grid_size=GRID_M))
        out.append(_polygonal(shapely.union(lot, rest, grid_size=GRID_M)))
    return out


def _is_square(poly: Polygon) -> bool:
    """Whether every corner is within about 12 degrees of a right angle."""
    ring = list(poly.simplify(FENCE_SIMPLIFY_M / 2.0).exterior.coords)[:-1]
    for k, (x, z) in enumerate(ring):
        ax, az = ring[k - 1][0] - x, ring[k - 1][1] - z
        bx, bz = ring[(k + 1) % len(ring)][0] - x, ring[(k + 1) % len(ring)][1] - z
        size = max(((ax * ax + az * az) * (bx * bx + bz * bz)) ** 0.5, 1e-9)
        if abs(ax * bx + az * bz) / size > SQUARE_COS:
            return False
    return True


def _obstacles(
    buildings: BuildingsResult,
    houses: set[str],
    graph: RoadGraph,
    parking: ParkingResult | None,
    water: WaterResult | None,
) -> tuple[list, list]:
    """(not-yard geometries, street-side geometries for frontage)."""
    out: list = []
    streets: list = []
    ends: dict[str, int] = {}  # node -> streets meeting there
    for e in graph.edges.values():
        if e.road_class not in SERVICE_CLASSES:
            for nid in (e.from_node, e.to_node):
                ends[nid] = ends.get(nid, 0) + 1
    for e in graph.edges.values():
        if len(e.polyline) < 2:
            continue
        line = LineString([(p[0], p[2]) for p in e.polyline])
        margin = 0.0 if e.road_class in SERVICE_CLASSES else SIDEWALK_M
        half = e.width_m / 2.0 + margin
        g = line.buffer(half, cap_style="flat")
        out.append(g)
        if e.road_class in SERVICE_CLASSES:
            continue
        # Flat ends leave a wedge open where two pieces of a street meet at a bend, and a hedge
        # grew across the road in it.
        for nid, p in ((e.from_node, e.polyline[0]), (e.to_node, e.polyline[-1])):
            if ends[nid] >= 2:
                out.append(Point(p[0], p[2]).buffer(half))
        # A house faces neither a deck nor a tunnel, but no yard runs under or over one: the
        # ground there is cut away.
        if not (e.tunnel or e.bridge):
            streets.append(g)
    for w in graph.pedestrian:
        if w.covered or len(w.polyline) < 2:
            continue
        g = LineString([(p[0], p[2]) for p in w.polyline]).buffer(w.width_m / 2.0, cap_style="flat")
        out.append(g)
        if w.kind == "sidewalk":
            streets.append(g)
    for b in buildings.buildings:
        if b.id not in houses:
            out.append(_polygonal(make_valid(Polygon(b.rings[0], b.rings[1:]))))
    if parking is not None:
        out.extend(
            _polygonal(make_valid(Polygon(lot.rings[0], lot.rings[1:]))) for lot in parking.lots
        )
    if water is not None:
        for wp in water.polygons:
            v, t = wp.vertices, wp.triangles
            tris = [Polygon([v[t[k]], v[t[k + 1]], v[t[k + 2]]]) for k in range(0, len(t) - 2, 3)]
            out.append(unary_union([g.buffer(0.01) for g in tris if g.area > 0]))
    return [g for g in out if not g.is_empty], streets


def build_yards(
    buildings: BuildingsResult,
    graph: RoadGraph,
    parking: ParkingResult | None = None,
    water: WaterResult | None = None,
) -> YardsResult:
    """Yards and fences for every building carrying a house hint (houses.build_house_hints)."""
    result = YardsResult()
    houses = [b for b in buildings.buildings if b.house is not None]
    if not houses:
        return result
    polys = [_polygonal(make_valid(Polygon(b.rings[0]))) for b in houses]
    house_ids = {b.id for b in houses}
    obstacles, streets = _obstacles(buildings, house_ids, graph, parking, water)
    obstacle_tree = STRtree(obstacles)
    street_tree = STRtree(streets) if streets else None
    # Voronoi cells of outline samples, unioned per house: the land nearer it than any other.
    # A point on a party wall is sampled from both houses; the first keeps it.
    seen: dict[tuple[float, float], int] = {}
    for i, p in enumerate(polys):
        for x, z in _samples(p):
            seen.setdefault((round(x, 2), round(z, 2)), i)
    points = list(seen)
    owner = list(seen.values())
    cells = shapely.voronoi_polygons(MultiPoint(points), ordered=True)
    by_house: list[list[Polygon]] = [[] for _ in houses]
    for k, cell in enumerate(cells.geoms):
        by_house[owner[k]].append(cell)
    backs: list[Polygon | None] = [None] * len(houses)

    def usable(lot, house):
        """The part of `lot` that can be `house`'s yard: no obstacles, touching the house."""
        if lot is None or lot.is_empty or house.is_empty:
            return Polygon()
        cut = [obstacles[j] for j in obstacle_tree.query(lot)] + [house]
        # A cut can leave a line or a point where two outlines touch, and the next overlay
        # refuses a collection of mixed dimension: polygons only then.
        lot = _polygonal(
            shapely.difference(lot, shapely.union_all(cut, grid_size=GRID_M), grid_size=GRID_M)
        )
        # Keep only the pieces touching the house (not land across a lane or behind a shed).
        reach = house.buffer(0.3)
        return unary_union([p for p in _polygons(lot) if p.intersects(reach)])

    boxes = [
        None if p.is_empty or b.house.get("street") is None else _box(b.rings[0], b.house)
        for b, p in zip(houses, polys, strict=True)
    ]
    # A row of attached houses gets its lot as one building, then the lot is divided.
    groups = _groups(boxes, polys)
    whole = [
        polys[row[0]] if len(row) == 1 else _polygonal(unary_union([polys[i] for i in row]))
        for row in groups
    ]
    group_boxes = [_group_box(row, boxes, houses) for row in groups]
    own = [
        _polygonal(
            shapely.intersection(
                _polygonal(_cells_union(cells)), house.buffer(LOT_REACH_M), grid_size=GRID_M
            )
        )
        for cells, house in zip(by_house, polys, strict=True)
    ]
    nearest = [
        own[row[0]] if len(row) == 1 else _polygonal(unary_union([own[i] for i in row]))
        for row in groups
    ]
    fair = [
        usable(land.intersection(house.buffer(SIDE_REACH_M)), house).area
        for land, house in zip(own, polys, strict=True)
    ]

    def divided(g: int, lot) -> list:
        row = groups[g]
        if len(row) == 1:
            return [lot]
        # Houses that overlap along the row leave part of one in the other's strip.
        return [
            _polygonal(
                shapely.difference(
                    piece, unary_union([polys[j] for j in row if j != i]), grid_size=GRID_M
                )
            )
            for i, piece in zip(row, _divide(lot, row, group_boxes[g], houses), strict=True)
        ]

    def too_small(g: int, lot) -> bool:
        """Whether any house of the group gets a yard under its FAIR_SHARE."""
        return any(
            fair[i] >= MIN_YARD_M2 and usable(piece, polys[i]).area < FAIR_SHARE * fair[i]
            for i, piece in zip(groups[g], divided(g, lot), strict=True)
        )

    shared, by_distance = _share_out(group_boxes, whole, nearest, too_small)
    result.by_distance = sum(len(groups[g]) for g in by_distance)
    lots: list = [None] * len(houses)
    # Land a house can't use (across a lane) is free for the others.
    shared = [usable(lot, house) for lot, house in zip(shared, whole, strict=True)]
    for g, lot in enumerate(_with_leftovers(shared, nearest)):
        # Where no square lot fitted the row, each house keeps its own nearest land too.
        pieces = [own[i] for i in groups[g]] if g in by_distance else divided(g, lot)
        for i, piece in zip(groups[g], pieces, strict=True):
            lots[i] = piece
    for i, b in enumerate(houses):
        h = b.house
        lot = lots[i]
        if lot is not None:
            near = polys[i].buffer(LOT_REACH_M)
            lot = _polygonal(shapely.intersection(lot, near, grid_size=GRID_M))
        lot = usable(lot, polys[i])
        if lot.is_empty:
            continue
        ring = b.rings[0]
        a, n = _frame(ring, h)
        rear = min((v[0] - a[0]) * n[0] + (v[1] - a[1]) * n[1] for v in ring)
        front = lot.intersection(_halfplane(a, n, 0.0))
        back = lot.intersection(_halfplane(a, (-n[0], -n[1]), -rear))
        side = lot.difference(front).difference(back)
        yard = Yard(house=b.id)
        for name, geom in (("front", front), ("back", back), ("side", side)):
            parts = [
                p.simplify(SIMPLIFY_M) for p in _polygons(make_valid(geom)) if p.area >= MIN_YARD_M2
            ]
            getattr(yard, name).extend(p for p in parts if not p.is_empty and p.is_valid)
        if yard.back:
            backs[i] = unary_union(yard.back)
        if yard.front:
            front_u = unary_union(yard.front)
            door = Point(h["door"])
            ray = LineString(
                [
                    (door.x - n[0] * 0.01, door.y - n[1] * 0.01),
                    (door.x + n[0] * LOT_REACH_M, door.y + n[1] * LOT_REACH_M),
                ]
            )
            pieces = [g for g in _lines(ray.intersection(front_u)) if g.distance(door) < 0.1]
            if pieces:
                end = max(pieces[0].coords, key=lambda q: Point(q).distance(door))
                if Point(end).distance(door) >= MIN_PATH_M:
                    yard.path = [tuple(h["door"]), (float(end[0]), float(end[1]))]
            if street_tree is not None:
                near = [streets[j] for j in street_tree.query(front_u.buffer(FRONTAGE_REACH_M))]
                if near:
                    edge = front_u.boundary.intersection(unary_union(near).buffer(FRONTAGE_REACH_M))
                    merged = linemerge(_lines(edge)) if _lines(edge) else edge
                    yard.frontage = [
                        [tuple(q) for q in g.coords] for g in _lines(merged) if g.length >= 1.0
                    ]
        if yard.front or yard.back or yard.side:
            result.yards.append(yard)
    # Fences where two backyards meet.
    back_idx = [i for i, g in enumerate(backs) if g is not None]
    if back_idx:
        tree = STRtree([backs[i] for i in back_idx])
        for k, i in enumerate(back_idx):
            for m in tree.query(backs[i].buffer(0.2)):
                j = back_idx[m]
                if j <= i:
                    continue
                shared = backs[i].boundary.intersection(backs[j].buffer(0.2))
                lines = _lines(shared)
                if not lines:
                    continue
                merged = linemerge(lines) if len(lines) > 1 else lines[0]
                for n_line, line in enumerate(sorted(_lines(merged), key=lambda g: g.coords[0])):
                    line = line.simplify(FENCE_SIMPLIFY_M)
                    if line.length < MIN_FENCE_M:
                        continue
                    result.fences.append(
                        Fence(
                            id=f"{houses[i].id}|{houses[j].id}|{n_line}",
                            houses=(houses[i].id, houses[j].id),
                            points=[(float(x), float(z)) for x, z in line.coords],
                        )
                    )
    log.info("yards: %s", result.counts())
    return result
