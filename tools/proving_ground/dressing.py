"""Dresses the Double Cross district: buildings on every block and trees along the streets.

Approach: walk the whole length of every street, curves included, on both sides, and drop lots
at a setback from the kerb, square to the street, so buildings face it and leave the sidewalk.
What stands at a spot comes from the approved plan's frontage list (`frontage`): towers and
shops downtown, flats and terraces in the residential quarter, houses in the suburbs, lock-ups
and sheds beside the turf, nothing along the parkway. A lot is kept only when none of its corners
(or its centre) lies within a per-class clearance of any road, inside the river, the banks, a
green, the rail strip, a bridge, the turf block or the roundabout, or on top of an existing
footprint; otherwise the walk moves on a few metres and tries again, so blocks fill up. One seeded
generator per zone gives the variety, in a fixed order, so the pack regenerates byte for byte.
"""

from __future__ import annotations

import itertools
import math
import random
from collections import Counter, defaultdict
from dataclasses import dataclass

from proving_ground import layout as L
from proving_ground.layout import District, Point, Way, insert_vertex, line

# Metres from a road's centreline that a lot must keep clear of, by highway class.
CLEARANCE = {
    "motorway": 18.0,
    "motorway_link": 14.0,
    "secondary": 11.0,
    "tertiary": 10.0,
    "tertiary_link": 9.0,
    "residential": 9.0,
    "living_street": 6.0,
    "service": 5.0,
    "footway": 4.0,
    "cycleway": 4.0,
    "path": 4.0,
    "steps": 3.0,
}
ALLEY_M = 3.5  # an alley squeezes between the backs of two rows
# Where a lot's front edge sits, measured from its own street's centreline.
FRONT_M = {"secondary": 12.0, "tertiary": 11.0, "residential": 10.0}
MEWS_FRONT_M = 6.5  # a lane has no sidewalk: its buildings stand close
INLETS = {name for name, *_ in L.plan()["inlets"]}
STATION_Z = (-335.0, -195.0)  # Harbour Street beside the downtown station
LINE_SLACK_M = 0.05  # so a lot standing right on the building line is not too close
END_MARGIN_M = 12.0  # frontage left clear at each end of a street
CITY_ZONES = ("west", "main")  # downtown: gaps in a row are filled with narrower buildings
INFILL_M = (16.0, 12.0, 8.0)
INFILL_LEVELS = 4
INFILL_STEP_M = 1.0
RETRY_M = 4.0  # how far the walk moves on when a lot does not fit
ROW_OFFSET_M = 9.0  # tree rows this far off an avenue's centreline
ROW_END_MARGIN_M = 15.0  # rows stop this far short of a street's end (signal heads, stop lines)
ROW_STEP_M = 8.0
ROW_ROAD_M = 7.5  # a row breaks where it comes this close to a road
CELL_M = 50.0
OUTLINE_STEP_M = 3.0  # a lot's outline is checked this often
TOWER_RADIUS_M = 220.0  # towers stand within this of the roundabout
TOWER_COUNT = 4
SHOPS = ("convenience", "clothes", "bakery", "hairdresser", "books", "electronics", "florist")
YARD_SPECIES = ("Acer saccharum", "Tilia americana", "Quercus rubra", "Betula papyrifera")
SEEDS = {"south": 7, "main": 11, "west": 17, "city": 13}
WEST_X = -640.0  # west of the lap, north of the river: the blocks down to Harbour Street
CITY_X = 60.0  # downtown ends and downtown residential begins here
# How the suburbs' blocks are laid out, measured on Ottawa's (Glebe, Hintonburg and Centretown,
# 2026-12-29): four houses in five face the two long streets, back to back; a short end has about
# two, shallow and wide with some 10 m behind them, or none and the corner yards run to the street.
SUBURB_X = (-850.0, 1100.0)  # beyond these streets there is no block behind the houses
TURF_SIDE = (535.0, 380.0, 860.0, 600.0)  # the lock-ups and sheds round the turf


@dataclass
class Lot:
    """A rectangle square to its street: `at` on the kerb line, `u` along it, `n` away from it."""

    at: Point
    u: Point
    n: Point
    width: float
    front: float
    depth: float

    def point(self, along: float, out: float) -> Point:
        return (
            self.at[0] + self.u[0] * along + self.n[0] * out,
            self.at[1] + self.u[1] * along + self.n[1] * out,
        )

    def slice(self, a: float, b: float) -> list[Point]:
        """The ring of the part from `a` to `b` metres along the lot."""
        near, far = self.front, self.front + self.depth
        return [self.point(a, near), self.point(b, near), self.point(b, far), self.point(a, far)]

    def corners(self) -> list[Point]:
        return self.slice(-self.width / 2.0, self.width / 2.0)

    def centre(self) -> Point:
        return self.point(0.0, self.front + self.depth / 2.0)


class _Index:
    """Road segments in 50 m cells, so a clearance test touches a handful of segments."""

    def __init__(self) -> None:
        self.cells: dict[tuple[int, int], list[tuple[Point, Point, float]]] = defaultdict(list)

    def add(self, a: Point, b: Point, clearance: float) -> None:
        for cx in range(int(min(a[0], b[0]) // CELL_M) - 1, int(max(a[0], b[0]) // CELL_M) + 2):
            for cz in range(int(min(a[1], b[1]) // CELL_M) - 1, int(max(a[1], b[1]) // CELL_M) + 2):
                self.cells[(cx, cz)].append((a, b, clearance))

    def too_close(self, p: Point, limit: float | None = None) -> bool:
        key = (int(p[0] // CELL_M), int(p[1] // CELL_M))
        for a, b, clearance in self.cells.get(key, ()):
            if _seg_dist(p, a, b) < (limit or clearance):
                return True
        return False


def _seg_dist(p: Point, a: Point, b: Point) -> float:
    dx, dz = b[0] - a[0], b[1] - a[1]
    l2 = dx * dx + dz * dz
    if l2 < 1e-9:
        return math.dist(p, a)
    t = max(0.0, min(1.0, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dz) / l2))
    return math.dist(p, (a[0] + dx * t, a[1] + dz * t))


def _bbox(ring: list[Point]) -> tuple[float, float, float, float]:
    xs = [p[0] for p in ring]
    zs = [p[1] for p in ring]
    return min(xs), min(zs), max(xs), max(zs)


def _overlaps(a: list[Point], b: list[Point]) -> bool:
    """Whether two convex rings overlap: no edge of either separates them."""
    for ring in (a, b):
        for p, q in zip(ring, [*ring[1:], ring[0]]):
            nx, nz = q[1] - p[1], p[0] - q[0]
            da = [x * nx + z * nz for x, z in a]
            db = [x * nx + z * nz for x, z in b]
            if max(da) <= min(db) + 1e-6 or max(db) <= min(da) + 1e-6:
                return False
    return True


def _inside(p: Point, ring: list[Point]) -> bool:
    x, z = p
    inside = False
    n = len(ring)
    for i in range(n):
        x1, z1 = ring[i]
        x2, z2 = ring[(i + 1) % n]
        if (z1 > z) != (z2 > z):
            xi = x1 + (z - z1) * (x2 - x1) / (z2 - z1)
            if xi > x:
                inside = not inside
    return inside


class _Exclusions:
    def __init__(self, d: District) -> None:
        self.index = _Index()
        for w in d.ways:
            clearance = CLEARANCE.get(w.tags.get("highway", ""), 0.0)
            if w.tags.get("footway") in ("sidewalk", "crossing"):
                continue  # buildings stand right at a sidewalk
            if w.tags.get("service") == "alley":
                clearance = ALLEY_M
            if clearance > 0.0:
                cls = w.tags.get("highway", "")
                for a, b in zip(w.points, w.points[1:]):
                    # Downtown every street has the same building line, so corner buildings
                    # stand level with their neighbours and none stands on the sidewalk.
                    city = zone_of(((a[0] + b[0]) / 2.0, (a[1] + b[1]) / 2.0)) in CITY_ZONES
                    if city and cls in FRONT_M:
                        self.index.add(a, b, L.BUILDING_LINE_M - LINE_SLACK_M)
                    elif city and w.tags.get("name") in INLETS:
                        self.index.add(a, b, MEWS_FRONT_M - LINE_SLACK_M)
                    else:
                        self.index.add(a, b, clearance)
        for points, half_width in d.keep_clear:
            for a, b in itertools.pairwise(points):
                self.index.add(a, b, half_width + 1.0)
        self.taken: dict[tuple[int, int], list[list[Point]]] = defaultdict(list)
        for group in (d.buildings, d.parking, d.service_areas, d.bridges):
            for area in group:
                self.claim(L.rect(*_bbox(area.ring)))
        if d.turf:
            self.claim(L.rect(*_bbox(d.turf)))
        self.polys = [
            (_bbox(a.ring), a.ring)
            for a in d.vegetation_areas
            if a.tags.get("natural") == "wood"
            or a.tags.get("landuse") == "grass"
            or a.tags.get("leisure") == "park"
        ]
        self.roundabout = (L.A_WEST, L.MAIN_AVENUES[1])

    @staticmethod
    def _cells(ring: list[Point]) -> list[tuple[int, int]]:
        x0, z0, x1, z1 = (int(v // CELL_M) for v in _bbox(ring))
        return [(x, z) for x in range(x0, x1 + 1) for z in range(z0, z1 + 1)]

    def rejects(self, ring: list[Point]) -> bool:
        x0, z0, x1, z1 = _bbox(ring)
        if x0 < -L.HALF_W + 10.0 or x1 > L.HALF_W - 10.0:
            return True
        if z0 < L.TOP_Z + 10.0 or z1 > L.BOTTOM_Z - 10.0:
            return True
        centre = (sum(p[0] for p in ring) / 4.0, sum(p[1] for p in ring) / 4.0)
        edge = [
            (a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n)
            for a, b in zip(ring, [*ring[1:], ring[0]], strict=True)
            for n in [max(1, math.ceil(math.dist(a, b) / OUTLINE_STEP_M))]
            for k in range(n)
        ]
        for p in [*edge, centre]:
            if abs(p[1] - L.river_centre(p[0])) < L.RIVER_HALF_W + 12.0:
                return True
            if math.dist(p, self.roundabout) < L.ROUNDABOUT_R + 12.0:
                return True
            if self.index.too_close(p):
                return True
            for box, poly in self.polys:
                if box[0] <= p[0] <= box[2] and box[1] <= p[1] <= box[3] and _inside(p, poly):
                    return True
        return any(_overlaps(ring, o) for c in self._cells(ring) for o in self.taken.get(c, ()))

    def claim(self, ring: list[Point]) -> None:
        for c in self._cells(ring):
            self.taken[c].append(ring)


def zone_of(p: Point) -> str:
    """South of the river the suburbs; north of it the west blocks, downtown and downtown
    residential, from west to east."""
    if p[1] > L.river_centre(p[0]):
        return "south"
    if p[0] < WEST_X:
        return "west"
    return "main" if p[0] < CITY_X else "city"


def frontage(street: str, cls: str, kerb: Point, n: Point) -> str:
    """What stands on the side `n` of a street at `kerb`: the plan's frontage list."""
    x, z = kerb
    zone = zone_of(kerb)
    if zone == "south":
        if street == "Oak Road" and cls == "tertiary":
            return "none"  # the parkway
        if street == "South Parade":
            return "houses" if n[1] < 0.0 else "none"
        if street in ("Cross Boulevard", "Trumpet Road", "Railway Crescent"):
            return "shops" if street == "Cross Boulevard" and z < 330.0 else "none"
        x0, z0, x1, z1 = TURF_SIDE
        if street == "Breaker Lane":
            return "sheds"
        if x0 <= x <= x1 and z0 <= z <= z1:
            return "lockups"
        px0, pz0, px1, pz1 = L.PARK
        if px0 <= x <= px1 and pz0 <= z <= pz1:
            return "cafes"  # outside the ring; the park fills the inside
        if abs(n[0]) > abs(n[1]) and SUBURB_X[0] <= x + n[0] <= SUBURB_X[1]:
            # A side street passes the short ends of its blocks: only the corner lots' side yards.
            return "none"
        return "suburb avenue" if cls == "tertiary" else "houses"
    if street == L.LOOP_ROAD:
        return "offices"
    if street == "Harbour Street" and STATION_Z[0] <= z <= STATION_Z[1]:
        return "shops" if n[0] > 0.0 else "none"  # across from the station
    if street == "Harbour Street":
        return "sheds" if n[0] > 0.0 else "none"
    if street == "Terrace Avenue" and zone != "city":
        return "flats" if n[1] > 0.0 else "none"
    if street == "River Lane":
        return "lofts" if n[1] < 0.0 else "none"
    if street.endswith(L.MEWS_SUFFIX):
        return "mews"
    if street in INLETS:
        return "inlet shops"
    if zone == "main":
        return "shops" if cls == "tertiary" else "downtown"
    if zone == "west":
        if cls == "tertiary":
            return "shops"
        return "west flats"
    if street == "Tenth Street":
        return "shops"
    return "flats" if street == "Riverside Avenue" else "residential"


def _pick(style: str, rng: random.Random) -> tuple[int, float, float, float, dict[str, str]]:
    """One lot in a style: units side by side, unit width, depth, gap to the next lot, tags."""
    roll = rng.random()
    low, mid = str(rng.randint(2, 3)), str(rng.randint(3, 6))
    shop = {"building": "retail", "shop": rng.choice(SHOPS), "building:levels": low}
    flats = {"building": "apartments", "building:levels": mid}
    office = {"building": "office", "building:levels": str(rng.randint(4, 8))}
    terrace = (4, 6.0, 11.0, 5.0, {"building": "terrace", "building:levels": "2"})
    if style == "shops":
        return (1, 12.0, 16.0, 0.0, shop)
    if style == "offices":
        return (1, 20.0, 18.0, 3.0, office) if roll < 0.55 else (1, 12.0, 16.0, 0.0, shop)
    if style == "downtown":
        if roll < 0.12:
            return (1, 30.0, 22.0, 4.0, {"amenity": "parking", "parking": "surface"})
        if roll < 0.45:
            return (1, 20.0, 18.0, 4.0, office)
        kind = "commercial" if roll < 0.6 else "apartments"
        return (1, 18.0, 16.0, 4.0, {**flats, "building": kind})
    if style == "west flats":
        if roll < 0.2:
            return (1, 12.0, 16.0, 0.0, shop)
        return (1, 20.0, 16.0, 3.0, flats)
    if style == "inlet shops":
        return (1, 9.0, 13.5, 0.0, shop)
    if style == "flats":
        return (1, 22.0, 16.0, 6.0, flats)
    if style == "residential":
        if roll < 0.1:
            return (1, 12.0, 14.0, 4.0, shop)
        return (1, 20.0, 16.0, 6.0, flats) if roll < 0.7 else terrace
    if style == "mews":
        if roll < 0.2:
            workshop = {"building": "warehouse", "building:levels": "1"}
            return (1, 14.0, 12.0, 2.0, workshop)
        if roll < 0.6:
            return (3, 6.0, 11.0, 2.0, {"building": "terrace", "building:levels": "3"})
        return (1, 15.0, 13.0, 2.0, {**flats, "building:levels": low})
    if style == "lofts":
        cafe = {"building": "retail", "amenity": "restaurant", "building:levels": "2"}
        return (1, 16.0, 14.0, 5.0, cafe if roll < 0.35 else flats)
    if style == "sheds":
        shed = {"building": "warehouse", "building:levels": low, "height": str(rng.randint(8, 12))}
        return (1, 30.0, 22.0, 8.0, shed)
    if style == "lockups":
        if roll < 0.4:
            vacant = {"building": "retail", "shop": "vacant", "building:levels": "1"}
            return (1, 12.0, 12.0, 2.0, vacant)
        return (1, 20.0, 14.0, 5.0, {"building": "warehouse", "building:levels": "1"})
    if style == "cafes":
        cafe = {"building": "retail", "building:levels": "1"}
        cafe["amenity"] = "ice_cream" if roll < 0.3 else "cafe"
        return (1, 14.0, 12.0, 16.0, cafe)
    if style == "suburb avenue" and roll < 0.12:
        return (1, 12.0, 12.0, 5.0, {**shop, "building:levels": "2"})
    if roll < 0.15:
        return terrace
    if roll < 0.35:
        semi = {"building": "semidetached_house", "building:levels": "2"}
        return (2, 7.0, rng.uniform(10.0, 13.0), 4.0, semi)
    house = {"building": "house", "building:levels": "2"}
    return (1, rng.uniform(9.0, 13.0), rng.uniform(9.5, 13.5), 5.0, house)


# What a building is made of, by kind: (weight, tags) with None for the kind's plain facade. The
# importer turns the material into a facade style and the colour into a tint (osm_import.facades).
BRICKS = ("red", "brown", "#a4553f", "#8a5a44")
PALE = ("beige", "cream", "tan", "#d3d3d3")
STONES = ("#d2b48c", "#d3d3d3", "#ac9c84", "#EEDFCC")
GLASS = ("#6f8fa8", "#7d9a94", "#8c8c8c", "")
SHOPFRONTS = ("", "red", "brown", "cream", "beige", "#7d8f7a", "#6b7f94", "#c98f5a")
FINISHES: dict[str, tuple[tuple[int, str, tuple[str, ...]], ...]] = {
    "retail": ((70, "", SHOPFRONTS), (18, "stone", STONES), (12, "brick", BRICKS)),
    "office": (
        (30, "glass", GLASS),
        (35, "concrete", ("", *PALE)),
        (20, "stone", STONES),
        (15, "brick", BRICKS),
    ),
    "apartments": ((45, "brick", BRICKS), (43, "concrete", ("", *PALE)), (12, "stone", STONES)),
    "warehouse": ((100, "", ("", "gray", "#7d8f7a", "#6b7f94", "brown")),),
}
CIVIC_DOWNTOWN = ("townhall", "library", "courthouse", "post_office", "college")
CIVIC_LOCAL = ("church", "school", "community_centre", "library")
CIVIC_SHARE = 0.07  # of downtown offices and of the flats elsewhere
OFFICE_SHARE = 0.4  # of downtown's flats that are offices instead


def _finish(tags: dict[str, str], zone: str, key: str) -> dict[str, str]:
    """The building's tags with its use settled and its walls' material and colour. Seeded by its
    address alone, so changing the mix never moves a building. Houses and terraces keep the
    game's own house palette, and empty shops the plain brick the tests look for."""
    rng = random.Random(key)
    tags = dict(tags)
    kind = tags["building"]
    if kind == "apartments" and zone == "main" and rng.random() < OFFICE_SHARE:
        kind = "office"
    if kind in ("office", "commercial", "apartments") and rng.random() < CIVIC_SHARE:
        kind = rng.choice(CIVIC_DOWNTOWN if zone == "main" else CIVIC_LOCAL)
        tags["building:levels"] = str(min(int(tags["building:levels"]), 4))
    tags["building"] = kind
    finishes = FINISHES.get("office" if kind == "commercial" else kind)
    if finishes is None or tags.get("shop") == "vacant":
        return tags
    _, material, colours = rng.choices(finishes, [f[0] for f in finishes])[0]
    colour = rng.choice(colours)
    if material:
        tags["building:material"] = material
    if colour:
        tags["building:colour"] = colour
    return tags


class _Walk:
    """A polyline by distance along it."""

    def __init__(self, points: list[Point]) -> None:
        self.points = list(points)
        self.s = [0.0]
        for a, b in itertools.pairwise(points):
            self.s.append(self.s[-1] + math.dist(a, b))
        self.length = self.s[-1]

    def at(self, s: float) -> Point:
        for i in range(1, len(self.s)):
            if s <= self.s[i] or i == len(self.s) - 1:
                a, b = self.points[i - 1], self.points[i]
                t = (s - self.s[i - 1]) / max(self.s[i] - self.s[i - 1], 1e-9)
                return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)
        return self.points[0]

    def frame(self, s: float, span: float) -> tuple[Point, Point]:
        """The point at `s` and the direction of the chord `span` long about it."""
        a = self.at(max(0.0, s - span / 2.0))
        b = self.at(min(self.length, s + span / 2.0))
        length = max(math.dist(a, b), 1e-9)
        return self.at(s), ((b[0] - a[0]) / length, (b[1] - a[1]) / length)


def build_dressing(d: District) -> None:
    """Buildings along every street, then trees; call after the streets and services."""
    ex = _Exclusions(d)
    rngs = {zone: random.Random(seed) for zone, seed in SEEDS.items()}
    numbers: Counter[str] = Counter()
    towers = 0
    detached = 0
    # The inlets' shops first, or the streets round the block would take their room.
    for w in sorted(d.ways, key=lambda w: (w.tags.get("name") not in INLETS, w.id)):
        cls = w.tags.get("highway", "")
        street = w.tags.get("name", "")
        mews = street.endswith(L.MEWS_SUFFIX)
        if (
            (cls not in FRONT_M and not mews and street not in INLETS)
            or w.tags.get("bridge")
            or w.tags.get("tunnel")
        ):
            continue
        if w.tags.get("junction") == "roundabout":
            continue
        walk = _Walk(w.points)  # the street as it is before driveways add vertices
        for side in (1.0, -1.0):
            ends = [
                L.BUILDING_LINE_M if zone_of(p) in CITY_ZONES else END_MARGIN_M
                for p in (w.points[0], w.points[-1])
            ]
            s = ends[0]
            last = walk.length - (ends[1] if street not in INLETS else 0.0)
            while s < last:
                kerb, u = walk.frame(s, 12.0)
                n = (-u[1] * side, u[0] * side)
                zone = zone_of(kerb)
                rng = rngs[zone]
                style = frontage(street, cls, kerb, n)
                if style == "none":
                    s += RETRY_M
                    continue
                units, unit_w, depth, gap, tags = _pick(style, rng)
                if (
                    style == "shops"
                    and towers < TOWER_COUNT
                    and math.dist(kerb, ex.roundabout) < TOWER_RADIUS_M
                    and rng.random() < 0.3
                ):
                    unit_w, depth = 20.0, 20.0
                    tags = {"building": rng.choice(("office", "apartments"))}
                    tags["building:levels"] = str(rng.randint(10, 16))
                front = FRONT_M.get(cls, MEWS_FRONT_M)
                if zone in CITY_ZONES and "building" in tags:
                    gap = 0.0  # downtown rows are unbroken
                    front = L.BUILDING_LINE_M if cls in FRONT_M else front
                width = units * unit_w
                infill = zone in CITY_ZONES and units == 1 and "building" in tags
                for narrow in (width, *(INFILL_M if infill else ())):
                    if narrow > width:
                        continue
                    kerb, u = walk.frame(s + narrow / 2.0, narrow)
                    n = (-u[1] * side, u[0] * side)
                    lot = Lot(kerb, u, n, narrow, front, depth)
                    if s + narrow <= last and not ex.rejects(lot.corners()):
                        break
                else:
                    s += INFILL_STEP_M if infill else RETRY_M
                    continue
                if narrow < width and "building:levels" in tags:
                    levels = min(int(tags["building:levels"]), INFILL_LEVELS)
                    tags = {**tags, "building:levels": str(levels)}
                width = narrow
                unit_w = width / units
                ex.claim(lot.corners())
                s += width + gap
                if "amenity" in tags and "building" not in tags:
                    d.area("parking", lot.corners(), **tags)
                    continue
                towers += int(tags["building:levels"]) >= 10
                for k in range(units):
                    numbers[street] += 1
                    address = {
                        "addr:street": street,
                        "addr:housenumber": str(200 + numbers[street]),
                    }
                    a = -width / 2.0 + k * unit_w
                    finished = _finish(tags, zone, "/".join(address.values()))
                    d.area("building", lot.slice(a, a + unit_w), **finished, **address)
                if tags["building"] == "house":
                    detached += 1
                    tree = lot.point(rng.uniform(-3.0, 3.0), lot.front + depth + 6.0)
                    if not ex.index.too_close(tree, ROW_ROAD_M):
                        species = rng.choice(YARD_SPECIES)
                        d.tree(tree, natural="tree", denotation="garden", species=species)
                    if detached % 2 == 0 and (cls == "residential" or street == "South Parade"):
                        _driveway(d, walk, s - gap - 3.0, lot, street)
    _tree_rows(d, ex)


def _driveway(d: District, walk: _Walk, s: float, lot: Lot, street: str) -> None:
    """From the street to the house front, near the lot's far end."""
    kerb = walk.at(s)
    along = (kerb[0] - lot.at[0]) * lot.u[0] + (kerb[1] - lot.at[1]) * lot.u[1]
    insert_vertex(d, street, kerb)
    d.way(line(kerb, lot.point(along, lot.front)), highway="service", service="driveway")


def _tree_rows(d: District, ex: _Exclusions) -> None:
    """Rows 9 m off both sides of every avenue and the north side of the bank road, broken at
    side streets, the river and the rail strip."""
    for w in sorted(d.ways, key=lambda w: w.id):
        lap = w.tags.get("name") == L.LOOP_ROAD
        if not (w.tags.get("highway") == "tertiary" or lap):
            continue
        if w.tags.get("bridge") or w.tags.get("tunnel"):
            continue
        walk = _Walk(w.points)
        count = int((walk.length - 2.0 * ROW_END_MARGIN_M) // ROW_STEP_M)
        for side in (1.0, -1.0):
            row: list[Point] = []
            for k in range(count + 1):
                at, u = walk.frame(ROW_END_MARGIN_M + k * ROW_STEP_M, 2.0)
                p = (at[0] - u[1] * side * ROW_OFFSET_M, at[1] + u[0] * side * ROW_OFFSET_M)
                clear = abs(p[1] - L.river_centre(p[0])) > L.RIVER_HALF_W + 10.0
                clear = clear and not ex.index.too_close(p, ROW_ROAD_M)
                clear = clear and (not lap or L.BANK_Z - 10.0 < p[1] < L.BANK_Z)
                if clear:
                    row.append(p)
                if row and (not clear or k == count):
                    if len(row) >= 3:
                        points = [L._r(q) for q in _corners_only(row)]
                        d.tree_rows.append(Way(d._id("veg"), points, {"natural": "tree_row"}))
                    row = []


def _corners_only(points: list[Point]) -> list[Point]:
    """The polyline without the vertices that lie on a straight line between their neighbours."""
    out = [points[0]]
    for i in range(1, len(points) - 1):
        if _seg_dist(points[i], out[-1], points[i + 1]) > 0.01:
            out.append(points[i])
    return [*out, points[-1]]
