"""Storefronts (add-shop-signs 1.1-1.3): shops, food places and listed services from the map,
each in a store-width bay of its building's street face, plus filler stores inside shopping
clusters and "For Lease" bays for vacant shops.

A bay records a category, the chain's Wikidata id when the shop has one, whether it is mapped,
filler or vacant, and a seed. The game turns the seed into a joke brand, so real business
names never reach the pack: this module never reads a shop's `name` tag.

Rules (design.md):
- Street faces are outer-ring edges of at least `min_face_m` with a street within
  `face_road_m` in front of them (within `facing_deg` of straight out), and not against
  another building. A building with no such face uses its one face nearest a street.
- A mapped shop goes to the face nearest it, among those on its address's street if there are any.
- A face under 12 m is one bay; a longer one splits into equal bays whose width is closest to
  8 m (always 6-10 m). When a face holds more mapped shops at its frontage (within
  `inside_m`) than bays, it splits into one bay per shop, however narrow, and the validation
  report lists it. Shops deeper inside a building (a mall's) take only free bays; the rest
  are counted as `inside` and get no sign.
- A bay with no mapped shop is filler only between two mapped shops on the same side of the
  same street less than `cluster_gap_m` apart, or inside a `landuse=retail` area.
- seed = first 4 bytes of BLAKE2s("<origin easting>,<origin northing>/<building osm id>/<face>/
  <bay>"): the city's pinned origin, so every district of a city agrees, and only OSM ids and
  geometry, so a re-export of the same data gives the same seeds.
"""

from __future__ import annotations

import hashlib
import logging
import math
from dataclasses import dataclass, field

from osm_import.facades import CIVIC
from osm_import.graph import RoadGraph
from osm_import.osm_data import BBox
from osm_import.projection import Projector
from osm_import.water import assemble_rings

log = logging.getLogger(__name__)

FOOD_AMENITIES = ("cafe", "restaurant", "fast_food", "bar", "pub", "ice_cream", "nightclub")
SERVICE_AMENITIES = (
    "pharmacy",
    "bank",
    "bureau_de_change",
    "cinema",
    "dentist",
    "doctors",
    "veterinary",
    "post_office",
    "car_rental",
)
AMENITIES = FOOD_AMENITIES + SERVICE_AMENITIES

# Game categories. The table maps raw OSM values to them; anything else is "shop".
CATEGORIES = (
    "cafe",
    "restaurant",
    "fast_food",
    "bar",
    "bakery",
    "convenience",
    "grocery",
    "pharmacy",
    "bank",
    "hair_beauty",
    "clothes",
    "auto",
    "electronics",
    "home",
    "books_gifts",
    "sports_bikes",
    "liquor",
    "health",
    "entertainment",
    "services",
    "shop",
)

CATEGORY_OF = {
    # amenities
    "cafe": "cafe",
    "ice_cream": "cafe",
    "restaurant": "restaurant",
    "fast_food": "fast_food",
    "bar": "bar",
    "pub": "bar",
    "nightclub": "bar",
    "pharmacy": "pharmacy",
    "bank": "bank",
    "bureau_de_change": "bank",
    "cinema": "entertainment",
    "dentist": "health",
    "doctors": "health",
    "veterinary": "health",
    "post_office": "services",
    "car_rental": "auto",
    # shops
    "coffee": "cafe",
    "tea": "cafe",
    "bakery": "bakery",
    "pastry": "bakery",
    "confectionery": "bakery",
    "deli": "grocery",
    "convenience": "convenience",
    "kiosk": "convenience",
    "newsagent": "convenience",
    "tobacco": "convenience",
    "e-cigarette": "convenience",
    "supermarket": "grocery",
    "greengrocer": "grocery",
    "butcher": "grocery",
    "seafood": "grocery",
    "health_food": "grocery",
    "chemist": "pharmacy",
    "medical_supply": "pharmacy",
    "hairdresser": "hair_beauty",
    "beauty": "hair_beauty",
    "cosmetics": "hair_beauty",
    "massage": "hair_beauty",
    "tattoo": "hair_beauty",
    "nails": "hair_beauty",
    "barber": "hair_beauty",
    "clothes": "clothes",
    "shoes": "clothes",
    "boutique": "clothes",
    "fashion_accessories": "clothes",
    "jewelry": "clothes",
    "second_hand": "clothes",
    "tailor": "clothes",
    "car_repair": "auto",
    "car": "auto",
    "car_parts": "auto",
    "tyres": "auto",
    "motorcycle": "auto",
    "electronics": "electronics",
    "mobile_phone": "electronics",
    "computer": "electronics",
    "hifi": "electronics",
    "video_games": "electronics",
    "furniture": "home",
    "hardware": "home",
    "doityourself": "home",
    "houseware": "home",
    "interior_decoration": "home",
    "florist": "home",
    "garden_centre": "home",
    "appliance": "home",
    "books": "books_gifts",
    "gift": "books_gifts",
    "stationery": "books_gifts",
    "art": "books_gifts",
    "music": "books_gifts",
    "musical_instrument": "books_gifts",
    "toys": "books_gifts",
    "variety_store": "books_gifts",
    "antiques": "books_gifts",
    "bicycle": "sports_bikes",
    "sports": "sports_bikes",
    "outdoor": "sports_bikes",
    "alcohol": "liquor",
    "wine": "liquor",
    "beverages": "liquor",
    "cannabis": "liquor",
    "optician": "health",
    "hearing_aids": "health",
    "laundry": "services",
    "dry_cleaning": "services",
    "copyshop": "services",
    "travel_agency": "services",
    "pawnbroker": "services",
    "money_lender": "services",
    "funeral_directors": "services",
    "pet": "services",
    "pet_grooming": "services",
    "photo": "services",
    "repair": "services",
}

# Categories a filler bay inside a retail area can take when no mapped shop is near.
RETAIL_FILL = ("cafe", "restaurant", "fast_food", "clothes", "convenience", "hair_beauty", "shop")

# Building kinds that never take filler (a mapped shop inside one still gets its bay), nor do
# buildings the house rules took for houses.
NO_FILLER_KINDS = {
    "house",
    "detached",
    "semidetached_house",
    "bungalow",
    "garage",
    "garages",
    "shed",
    "carport",
    "roof",
    "hut",
    "church",
    "cathedral",
    "chapel",
    "mosque",
    "synagogue",
    "temple",
    "school",
    "university",
    "college",
    "hospital",
    "parking",
    "government",
    "civic",
    "fire_station",
    "train_station",
    "transportation",
    "construction",
    "apartments",
    "residential",
    "terrace",
    "residence",
    "dormitory",
    "greenhouse",
    "stadium",
    "grandstand",
}

# Streets a shop faces: drivable roads without motorways, their ramps and service lanes.
STREET_CLASSES = {
    "trunk",
    "primary",
    "primary_link",
    "secondary",
    "secondary_link",
    "tertiary",
    "tertiary_link",
    "unclassified",
    "residential",
    "living_street",
    "pedestrian",
}

DEFAULTS = {
    "face_road_m": 25.0,
    "min_face_m": 4.0,
    "shop_building_m": 15.0,
    "inside_m": 20.0,
    "facing_deg": 45.0,
    # Another building at any of these distances in front of a face: a party wall, or a gap too
    # narrow for a shop window and door.
    "wall_probes_m": (1.0, 2.5),
    "cluster_gap_m": 60.0,
    "cluster_offset_m": 30.0,
    "fallback_road_m": 250.0,
    "bay_target_m": 8.0,
    "bay_min_m": 6.0,
    "bay_max_m": 10.0,
    "single_bay_below_m": 12.0,
}

KINDS = ("mapped", "filler", "vacant")
GRID_M = 50.0
PROBE_SHARES = (0.25, 0.5, 0.75)  # where along a face its front is checked for a neighbour
MIDDLE_PROBE = 1  # a neighbour here: the face has no street at all


def storefronts_query(bbox: BBox) -> str:
    b = bbox.overpass()
    amenities = "|".join(sorted(set(AMENITIES) | CIVIC))
    return (
        f"[out:json][timeout:180];("
        f'nwr["shop"]({b});'
        f'nwr["disused:shop"]({b});'
        f'nwr["office"]({b});'
        f'nwr["amenity"~"^({amenities})$"]({b});'
        ");out tags center;("
        f'way["landuse"="retail"]({b});'
        f'relation["landuse"="retail"]({b});'
        ");out geom;"
    )


def classify(tags: dict) -> tuple[str, str] | None:
    """(category, kind) for a shop or amenity's tags: kind "mapped" or "vacant". None when the
    element isn't a storefront. Never reads `name`."""
    shop = tags.get("shop")
    amenity = tags.get("amenity")
    if shop in ("vacant", "no", "none"):
        return CATEGORY_OF.get(tags.get("disused:shop", ""), "shop"), "vacant"
    if shop:
        return CATEGORY_OF.get(shop, "shop"), "mapped"
    if amenity in AMENITIES:
        return CATEGORY_OF[amenity], "mapped"
    if tags.get("disused:shop"):
        return CATEGORY_OF.get(tags["disused:shop"], "shop"), "vacant"
    return None


def chain_of(tags: dict) -> str | None:
    """The chain's Wikidata id ("Q175106"), or None. The brand's name is never kept."""
    qid = (tags.get("brand:wikidata") or "").strip().split(";")[0].strip()
    if len(qid) > 1 and qid[0] == "Q" and qid[1:].isdigit():
        return qid
    return None


def bay_count(length: float, r: dict) -> int:
    """The count of equal bays within the 6-10 m bounds whose width is closest to
    bay_target_m (the fewer bays on a tie); one bay under 12 m."""
    if length < r["single_bay_below_m"]:
        return 1
    lo = max(1, math.ceil(length / r["bay_max_m"]))
    hi = max(lo, math.floor(length / r["bay_min_m"]))
    return min(range(lo, hi + 1), key=lambda n: (abs(length / n - r["bay_target_m"]), n))


def bay_seed(location: str, building_osm_id: int, face: int, bay: int) -> int:
    key = f"{location}/{building_osm_id}/{face}/{bay}".encode()
    return int.from_bytes(hashlib.blake2s(key, digest_size=4).digest(), "big")


@dataclass
class StreetSeg:
    a: tuple[float, float]
    b: tuple[float, float]
    street: str  # the road's name, or "way<osm id>" when it has none
    name: str | None
    road_class: str = ""


@dataclass
class Face:
    building: str
    osm_id: int
    kind: str
    index: int  # edge index in the outer ring
    a: tuple[float, float]
    b: tuple[float, float]
    seg: StreetSeg | None
    road_d: float
    street_face: bool
    house: bool = False  # the house rules (houses.py) took the building for a house

    @property
    def length(self) -> float:
        return math.hypot(self.b[0] - self.a[0], self.b[1] - self.a[1])

    def t_of(self, x: float, z: float) -> float:
        dx, dz = self.b[0] - self.a[0], self.b[1] - self.a[1]
        l2 = dx * dx + dz * dz
        if l2 == 0.0:
            return 0.5
        return max(0.0, min(1.0, ((x - self.a[0]) * dx + (z - self.a[1]) * dz) / l2))

    def point(self, t: float) -> tuple[float, float]:
        return (
            self.a[0] + (self.b[0] - self.a[0]) * t,
            self.a[1] + (self.b[1] - self.a[1]) * t,
        )


@dataclass
class Bay:
    face: Face
    index: int
    count: int
    category: str = ""
    kind: str = ""  # mapped | filler | vacant | "" (no store)
    chain: str | None = None
    seed: int = 0

    @property
    def t0(self) -> float:
        return self.index / self.count

    @property
    def t1(self) -> float:
        return (self.index + 1) / self.count

    @property
    def centre(self) -> tuple[float, float]:
        return self.face.point((self.t0 + self.t1) / 2)

    @property
    def width(self) -> float:
        return self.face.length / self.count

    def to_dict(self) -> dict:
        a = self.face.point(self.t0)
        b = self.face.point(self.t1)
        out = {
            "id": f"{self.face.building}/{self.face.index}/{self.index}",
            "building": self.face.building,
            "a": [round(a[0], 2), round(a[1], 2)],
            "b": [round(b[0], 2), round(b[1], 2)],
            "category": self.category,
            "kind": self.kind,
            "seed": self.seed,
        }
        if self.chain:
            out["chain"] = self.chain
        if self.face.seg is not None and self.face.seg.name:
            out["street"] = self.face.seg.name
        return out


@dataclass
class StorefrontsResult:
    bays: list[Bay] = field(default_factory=list)
    unplaced: int = 0  # mapped shops with no building near them
    inside: int = 0  # shops deep inside a building (a mall) with no free bay on its face
    narrow_faces: list[str] = field(default_factory=list)  # faces split under bay_min_m
    fallback_faces: int = 0  # shops placed on a face beyond face_road_m

    def counts(self) -> dict:
        out: dict[str, int] = {k: 0 for k in KINDS}
        for b in self.bays:
            out[b.kind] += 1
        out["unplaced"] = self.unplaced
        out["inside"] = self.inside
        out["fallback_faces"] = self.fallback_faces
        out["narrow_faces"] = len(self.narrow_faces)
        return out

    def categories(self) -> dict:
        out: dict[str, int] = {}
        for b in self.bays:
            out[b.category] = out.get(b.category, 0) + 1
        return dict(sorted(out.items()))

    def to_dict(self) -> dict:
        return {
            "schema_version": 0,
            "units": "metres, x east, z south; a to b runs along the face with the street on the right",
            "bays": [b.to_dict() for b in self.bays],
        }


class _SegGrid:
    def __init__(self, segs: list[StreetSeg]) -> None:
        self.cells: dict[tuple[int, int], list[StreetSeg]] = {}
        for s in segs:
            x0, x1 = sorted((s.a[0], s.b[0]))
            z0, z1 = sorted((s.a[1], s.b[1]))
            for i in range(math.floor(x0 / GRID_M), math.floor(x1 / GRID_M) + 1):
                for j in range(math.floor(z0 / GRID_M), math.floor(z1 / GRID_M) + 1):
                    self.cells.setdefault((i, j), []).append(s)

    def near(self, x: float, z: float, radius: float) -> list[StreetSeg]:
        r = math.ceil(radius / GRID_M)
        ci, cj = math.floor(x / GRID_M), math.floor(z / GRID_M)
        seen: dict[int, StreetSeg] = {}
        for i in range(ci - r, ci + r + 1):
            for j in range(cj - r, cj + r + 1):
                for s in self.cells.get((i, j), ()):
                    seen[id(s)] = s
        return list(seen.values())


def _closest_on_seg(x: float, z: float, s: StreetSeg) -> tuple[float, tuple[float, float]]:
    dx, dz = s.b[0] - s.a[0], s.b[1] - s.a[1]
    l2 = dx * dx + dz * dz
    t = 0.0 if l2 == 0.0 else max(0.0, min(1.0, ((x - s.a[0]) * dx + (z - s.a[1]) * dz) / l2))
    px, pz = s.a[0] + dx * t, s.a[1] + dz * t
    return math.hypot(x - px, z - pz), (px, pz)


def _point_in_ring(x: float, z: float, ring: list[tuple[float, float]]) -> bool:
    inside = False
    j = len(ring) - 1
    for i in range(len(ring)):
        xi, zi = ring[i]
        xj, zj = ring[j]
        if (zi > z) != (zj > z) and x < (xj - xi) * (z - zi) / (zj - zi) + xi:
            inside = not inside
        j = i
    return inside


def _signed_area(ring: list[tuple[float, float]]) -> float:
    return 0.5 * sum(
        ring[i][0] * ring[(i + 1) % len(ring)][1] - ring[(i + 1) % len(ring)][0] * ring[i][1]
        for i in range(len(ring))
    )


def _street_segs(graph: RoadGraph) -> list[StreetSeg]:
    segs: list[StreetSeg] = []
    for eid in sorted(graph.edges):
        e = graph.edges[eid]
        if e.road_class not in STREET_CLASSES or e.tunnel:
            continue
        street = e.name or f"way{e.osm_way_id}"
        pts = [(p[0], p[2]) for p in e.polyline]
        for i in range(len(pts) - 1):
            segs.append(StreetSeg(pts[i], pts[i + 1], street, e.name, e.road_class))
    # Pedestrian streets (Sparks Street) are shop streets too; footpaths and covered
    # passages aren't.
    for w in sorted(graph.pedestrian, key=lambda w: w.id):
        if w.kind != "pedestrian" or w.covered:
            continue
        street = w.name or f"way{w.osm_way_id}"
        pts = [(p[0], p[2]) for p in w.polyline]
        for i in range(len(pts) - 1):
            segs.append(StreetSeg(pts[i], pts[i + 1], street, w.name, w.kind))
    return segs


def _faces(buildings, grid: _SegGrid, r: dict, covered) -> dict[str, list[Face]]:
    """Every outer-ring edge of each building, with its nearest street in front of it: the
    direction to the street within `facing_deg` of the face's outward normal. A face whose
    outside is another building (a party wall, or a gap too narrow for a door) has no street; one
    a neighbour covers in part keeps its street, for a shop mapped there, but is no street face.
    Faces are oriented so the outside (the street) is on the right of a -> b in x-east,
    z-south coordinates."""
    out: dict[str, list[Face]] = {}
    reach = max(r["face_road_m"], r["fallback_road_m"])
    for bld in buildings:
        ring = list(bld.rings[0])
        if len(ring) < 3:
            continue
        # x east, z south: a positive shoelace area is clockwise seen from above (y up), and
        # then the outside of each edge is on its left. Reverse those rings so it's on the right.
        if _signed_area(ring) > 0:
            ring.reverse()
        faces: list[Face] = []
        n = len(ring)
        for i in range(n):
            a, b = ring[i], ring[(i + 1) % n]
            dx, dz = b[0] - a[0], b[1] - a[1]
            length = math.hypot(dx, dz)
            if length < 1e-6:
                continue
            # Right of a->b in (x, z) is (-dz, dx) rotated: outward normal.
            nx, nz = -dz / length, dx / length
            mx, mz = (a[0] + b[0]) / 2, (a[1] + b[1]) / 2
            best, best_d = None, math.inf
            facing = math.cos(math.radians(r["facing_deg"]))
            walled = [
                any(
                    covered(a[0] + dx * t + nx * m, a[1] + dz * t + nz * m, bld.id)
                    for m in r["wall_probes_m"]
                )
                for t in PROBE_SHARES
            ]
            if not walled[MIDDLE_PROBE]:
                for s in grid.near(mx, mz, reach):
                    d, (px, pz) = _closest_on_seg(mx, mz, s)
                    if d >= best_d or d > reach or d == 0.0:
                        continue
                    if ((px - mx) * nx + (pz - mz) * nz) / d < facing:
                        continue  # the street is behind or beside this face
                    best, best_d = s, d
            street_face = (
                best is not None
                and best_d <= r["face_road_m"]
                and length >= r["min_face_m"]
                and not any(walled)
            )
            faces.append(
                Face(
                    bld.id,
                    bld.osm_id,
                    bld.kind,
                    i,
                    a,
                    b,
                    best,
                    best_d,
                    street_face,
                    getattr(bld, "house", None) is not None,
                )
            )
        out[bld.id] = faces
    return out


def _side(bay: Bay) -> tuple[float, float]:
    """Unit vector from the street to the bay: bays on the same side point the same way."""
    seg = bay.face.seg
    cx, cz = bay.centre
    _, (px, pz) = _closest_on_seg(cx, cz, seg)
    dx, dz = cx - px, cz - pz
    d = math.hypot(dx, dz) or 1.0
    return dx / d, dz / d


def _dot(u: tuple[float, float], v: tuple[float, float]) -> float:
    return u[0] * v[0] + u[1] * v[1]


# Distances compared to pick a face or a bay are rounded to this many decimals first, so a
# shop exactly between two (a generated district's shop at its building's centre) goes to
# the lower index on every platform instead of to whichever side float noise favours.
TIE_DECIMALS = 3


def _face_distance(f: Face, x: float, z: float) -> tuple[float, int]:
    px, pz = f.point(f.t_of(x, z))
    return (round(math.hypot(px - x, pz - z), TIE_DECIMALS), f.index)


def _retail_rings(
    payload: dict, proj: Projector
) -> tuple[list[list[tuple[float, float]]], list[list[tuple[float, float]]]]:
    """(outer rings, inner rings) of the retail areas; relation members are joined into
    closed rings first, as for water."""
    outers: list[list[tuple[float, float]]] = []
    inners: list[list[tuple[float, float]]] = []
    for el in sorted(payload.get("elements", []), key=lambda e: (e["type"], e["id"])):
        if el.get("tags", {}).get("landuse") != "retail":
            continue
        if el["type"] == "way" and len(el.get("geometry") or []) >= 3:
            outers.append([proj.to_local(p["lat"], p["lon"]) for p in el["geometry"]])
        elif el["type"] == "relation":
            outer, inner, _ = assemble_rings(el.get("members", []))
            outers.extend([proj.to_local(lat, lon) for lat, lon in ring] for ring in outer)
            inners.extend([proj.to_local(lat, lon) for lat, lon in ring] for ring in inner)
    return outers, inners


def _in_footprint(x: float, z: float, rings: list[list[tuple[float, float]]]) -> bool:
    """Inside the outer ring and outside every hole (a courtyard)."""
    return _point_in_ring(x, z, rings[0]) and not any(_point_in_ring(x, z, h) for h in rings[1:])


def build_storefronts(
    payload: dict,
    bbox: BBox,
    proj: Projector,
    graph: RoadGraph,
    buildings,
    rules: dict | None = None,
) -> StorefrontsResult:
    r = dict(DEFAULTS)
    r.update({k: v for k, v in (rules or {}).items() if not k.startswith("_")})
    res = StorefrontsResult()
    location = f"{proj.frame.origin_easting:.0f},{proj.frame.origin_northing:.0f}"
    min_x, min_z, max_x, max_z = proj.bbox_local(bbox)
    grid = _SegGrid(_street_segs(graph))
    blds = sorted(buildings.buildings, key=lambda b: b.id)

    # Buildings by grid cell, for finding the one a shop stands in.
    bgrid: dict[tuple[int, int], list] = {}
    for bld in blds:
        xs = [p[0] for p in bld.rings[0]]
        zs = [p[1] for p in bld.rings[0]]
        for i in range(math.floor(min(xs) / GRID_M), math.floor(max(xs) / GRID_M) + 1):
            for j in range(math.floor(min(zs) / GRID_M), math.floor(max(zs) / GRID_M) + 1):
                bgrid.setdefault((i, j), []).append(bld)

    def covered(x: float, z: float, own: str) -> bool:
        for bld in bgrid.get((math.floor(x / GRID_M), math.floor(z / GRID_M)), ()):
            if bld.id != own and _in_footprint(x, z, bld.rings):
                return True
        return False

    faces = _faces(blds, grid, r, covered)

    def building_at(x: float, z: float):
        ci, cj = math.floor(x / GRID_M), math.floor(z / GRID_M)
        near = {}
        for i in (ci - 1, ci, ci + 1):
            for j in (cj - 1, cj, cj + 1):
                for bld in bgrid.get((i, j), ()):
                    near[bld.id] = bld
        best, best_d = None, r["shop_building_m"]
        for bid in sorted(near):
            bld = near[bid]
            ring = bld.rings[0]
            if _in_footprint(x, z, bld.rings):
                return bld
            for k in range(len(ring)):
                s = StreetSeg(ring[k], ring[(k + 1) % len(ring)], "", None)
                d, _ = _closest_on_seg(x, z, s)
                if d < best_d:
                    best, best_d = bld, d
        return best

    # 1. Mapped and vacant shops onto faces.
    # Per face: (position along it, category, kind, chain, distance from the face).
    shops_on_face: dict[tuple[str, int], list[tuple[float, str, str, str | None, float]]] = {}
    for el in sorted(payload.get("elements", []), key=lambda e: (e["type"], e["id"])):
        tags = el.get("tags", {})
        if tags.get("landuse") == "retail" and not tags.get("shop"):
            continue
        got = classify(tags)
        if got is None:
            continue
        c = el.get("center") or {"lat": el.get("lat"), "lon": el.get("lon")}
        if c.get("lat") is None:
            continue
        x, z = proj.to_local(c["lat"], c["lon"])
        if not (min_x <= x <= max_x and min_z <= z <= max_z):
            continue
        bld = building_at(x, z)
        if bld is None or not faces.get(bld.id):
            res.unplaced += 1
            continue
        cands = [f for f in faces[bld.id] if f.street_face]
        if not cands:
            with_road = [f for f in faces[bld.id] if f.seg is not None]
            if not with_road:
                res.unplaced += 1
                continue
            cands = [min(with_road, key=lambda f: (f.road_d, f.index))]
            res.fallback_faces += 1
        # A shop in a building between two streets opens on the one in its address.
        # It keeps its place at the frontage (not deep inside, like a mall's shop) when it moves.
        inside_by = min(_face_distance(f, x, z)[0] for f in cands)
        address = tags.get("addr:street")
        if address:
            cands = [f for f in cands if f.seg.name == address] or cands
        face = min(cands, key=lambda f, x=x, z=z: _face_distance(f, x, z))
        category, kind = got
        shops_on_face.setdefault((bld.id, face.index), []).append(
            (face.t_of(x, z), category, kind, chain_of(tags), inside_by)
        )

    # 2. Bays per street face (and per fallback face holding shops).
    all_bays: list[Bay] = []
    for bid in sorted(faces):
        for f in faces[bid]:
            shops = sorted(
                shops_on_face.get((bid, f.index), []), key=lambda s: (round(s[0], 6), s[1])
            )
            if not f.street_face and not shops:
                continue
            n = bay_count(f.length, r)
            # Shops at the frontage (within inside_m of the face) each get a bay, splitting
            # the face if they must. Shops deeper inside (a mall's) only take free bays.
            front = [sh for sh in shops if sh[4] <= r["inside_m"]]
            inside = [sh for sh in shops if sh[4] > r["inside_m"]]
            if len(front) > n:
                n = len(front)
                if f.length / n < r["bay_min_m"]:
                    res.narrow_faces.append(f"{bid}/{f.index}")
            bays = [Bay(f, i, n) for i in range(n)]
            if len(front) == n:
                for bay, sh in zip(bays, front, strict=True):
                    bay.category, bay.kind, bay.chain = sh[1], sh[2], sh[3]
            else:
                for t, category, kind, chain, _d in front:
                    free = [b for b in bays if not b.kind]
                    bay = min(
                        free,
                        key=lambda b: (round(abs((b.t0 + b.t1) / 2 - t), TIE_DECIMALS), b.index),
                    )
                    bay.category, bay.kind, bay.chain = category, kind, chain
            for t, category, kind, chain, _d in sorted(inside, key=lambda sh: (sh[4], sh[0])):
                free = [b for b in bays if not b.kind]
                if not free:
                    res.inside += 1
                    continue
                bay = min(
                    free, key=lambda b: (round(abs((b.t0 + b.t1) / 2 - t), TIE_DECIMALS), b.index)
                )
                bay.category, bay.kind, bay.chain = category, kind, chain
            all_bays.extend(bays)

    # 3. Filler inside clusters and retail areas.
    anchors: dict[str, list[Bay]] = {}
    for b in all_bays:
        if b.kind == "mapped" and b.face.seg is not None:
            anchors.setdefault(b.face.seg.street, []).append(b)
    retail, retail_holes = _retail_rings(payload, proj)
    gap = r["cluster_gap_m"]
    for b in all_bays:
        if b.kind or b.face.seg is None or not b.face.street_face:
            continue
        if b.face.kind in NO_FILLER_KINDS or b.face.house:
            continue
        cx, cz = b.centre
        side = _side(b)
        strip = [
            a
            for a in anchors.get(b.face.seg.street, ())
            if math.hypot(a.centre[0] - cx, a.centre[1] - cz) < gap and _dot(_side(a), side) > 0.0
        ]
        between = False
        for i, a in enumerate(strip):
            for c in strip[i + 1 :]:
                ax, az = a.centre
                bx, bz = c.centre
                dx, dz = bx - ax, bz - az
                l2 = dx * dx + dz * dz
                if l2 == 0.0 or math.sqrt(l2) >= gap:
                    continue
                t = ((cx - ax) * dx + (cz - az) * dz) / l2
                if 0.0 < t < 1.0:
                    off = abs((cx - ax) * dz - (cz - az) * dx) / math.sqrt(l2)
                    if off <= r["cluster_offset_m"]:
                        between = True
                        break
            if between:
                break
        in_retail = (
            not between
            and any(_point_in_ring(cx, cz, ring) for ring in retail)
            and not any(_point_in_ring(cx, cz, ring) for ring in retail_holes)
        )
        if not (between or in_retail):
            continue
        b.kind = "filler"
        b.seed = bay_seed(location, b.face.osm_id, b.face.index, b.index)
        mapped = [a for a in strip if a.kind == "mapped"]
        if mapped:
            nearest = min(
                mapped,
                key=lambda a: (
                    round(math.hypot(a.centre[0] - cx, a.centre[1] - cz), TIE_DECIMALS),
                    a.face.building,
                ),
            )
            b.category = nearest.category
        else:
            b.category = RETAIL_FILL[b.seed % len(RETAIL_FILL)]

    for b in all_bays:
        if b.kind:
            if not b.seed:
                b.seed = bay_seed(location, b.face.osm_id, b.face.index, b.index)
            res.bays.append(b)
    log.info("storefronts: %s", res.counts())
    return res
