"""Layout of the Double Cross proving ground in local metres (x east, z south, origin where the
map centre was before it grew south). No clock, no random input, so the same code gives the same
district every time.

Every street comes from the approved road plan in `roads.json` (update-playground, version 4):
one comical map with every area type. Downtown is top left, downtown residential top right with
the waterfront below it, the suburbs at the bottom. The lap is still a figure eight: street level
through downtown and the roundabout, over the river on the centre bridge, round the raised bottom
lobe, back over the river, one block inland above the waterfront and down through an S-turn. Every
road loops back into the network; nothing leaves the map. This file adds what stands on the
streets that tests and missions rely on (services, the turf, the park, garages, paths, the rail
strip); `dressing.py` fills the rest with buildings and trees.
"""

from __future__ import annotations

import itertools
import json
import math
from dataclasses import dataclass, field
from functools import cache
from pathlib import Path

from shapely.geometry import LineString
from shapely.ops import polygonize, unary_union

Point = tuple[float, float]

HALF_W = 1200.0
TOP_Z, BOTTOM_Z = -800.0, 1000.0
ROADS_PATH = Path(__file__).with_name("roads.json")
SIDEWALK_STREETS = ("secondary", "tertiary", "residential")
BUILDING_LINE_M = 10.0  # downtown's fronts and corners stand this far from every street's middle
SIDEWALK_M = BUILDING_LINE_M - 3.5  # from the curb of a two-lane street to the shopfronts
SIDEWALK_MID_M = 3.5 + SIDEWALK_M / 2  # its middle, from the street's centreline
SIGNAL_ON_STREET_M = 0.05  # lights this close to a street's line stand on it
INLET_WALK_M = 3.0  # beside an inlet street, from its curb to the shopfronts
INLET_WALK_MID_M = 3.5 + INLET_WALK_M / 2
ROADWAY_M = 5.0  # a sidewalk stops this far from the middle of a street it would cross
CROSSWALK_M = SIDEWALK_MID_M  # from the middle of the junction: in line with the sidewalks
DOWNTOWN = (-960.0, -600.0, -5.0, 10.0)
MEWS_SUFFIX = " Mews"  # the lanes through downtown residential's blocks

TOWN = "Double Cross"
LOOP_ROAD = "Double Cross Loop"
HIGHWAY = "Double Cross Highway"
RIVER = "Cross River"
GANG_TURF = "the Double Cross"

# River: a band across the middle with a little wave; the bank road keeps clear of it.
RIVER_HALF_W = 35.0
# The horizontal straight: loop road west of the crossing, highway east of it. It sits 60 m
# north of the water so the viaduct crossing both has room to change height between them
# at a motorway grade; the strip between is grass and the riverside path.
BANK_Z = -40.0


def river_centre(x: float) -> float:
    return 100.0 + 15.0 * math.sin((x + 200.0) / 300.0)


# The lap's street-level lobe, a rounded rectangle whose south side is the bank road.
A_WEST, A_NORTH = -620.0, -540.0
A_CORNER = 110.0
ROUNDABOUT_R = 34.0

# Lines the sites hang on.
MAIN_AVENUES = (-140.0, -270.0, -400.0)  # z; the roundabout sits on the middle one
MAIN_STREETS = (-470.0, -320.0, -170.0)  # x; First, Second and Third Street
FIRE_STREET_X = 200.0  # Fourth Street
PARK = (-850.0, 400.0, -650.0, 550.0)  # the ring's centre lines round Cross Park
TURF = (550.0, 400.0, 750.0, 550.0)  # 8 Lane to 9 Lane, Park Road to Mid Road
TURF_ALLEY_X = 650.0
TURF_ALLEY_Z = 475.0
MILL_BRIDGE_X = -320.0
EAST_BRIDGE_X = 1100.0
TOP_ROAD_Z = -600.0  # Terrace Avenue's downtown part
GREENBELT_TOP = -625.0
GREENBELT_LEFT = -1095.0
GREENBELT_SOUTH = 912.0  # woods south of the railway
RAIL_LOOP_X, RAIL_LOOP_SOUTH = 1000.0, 955.0  # and clear of its turning loop

STEP_M = 12.0  # arc sampling


@dataclass
class Way:
    id: int
    points: list[Point]
    tags: dict[str, str]


@dataclass
class Area:
    """A closed polygon feature for one of the layer files (outer ring, optional inners)."""

    id: int
    ring: list[Point]
    tags: dict[str, str]
    inners: list[list[Point]] = field(default_factory=list)


@dataclass
class Spot:
    """A standalone tagged node for a layer file (a tree, a service, an entrance)."""

    id: int
    at: Point
    tags: dict[str, str]


@dataclass
class District:
    ways: list[Way] = field(default_factory=list)
    node_tags: list[tuple[Point, dict[str, str]]] = field(default_factory=list)
    water: list[Area] = field(default_factory=list)
    buildings: list[Area] = field(default_factory=list)
    parking: list[Area] = field(default_factory=list)
    bridges: list[Area] = field(default_factory=list)
    vegetation_areas: list[Area] = field(default_factory=list)
    trees: list[Spot] = field(default_factory=list)
    tree_rows: list[Way] = field(default_factory=list)
    service_areas: list[Area] = field(default_factory=list)
    spawn: tuple[float, float, float] = (0.0, 0.0, 0.0)  # x, z, heading degrees (0 N, 90 E)
    start_line: tuple[Point, Point] = ((0.0, 0.0), (0.0, 1.0))  # point, direction of travel
    loop_names: tuple[str, ...] = (LOOP_ROAD, HIGHWAY, "Loop Circle")
    turf: list[Point] = field(default_factory=list)
    access: list[tuple[str, Point]] = field(default_factory=list)  # the ways on and off the lap
    rail: list[Way] = field(default_factory=list)  # the track, also in `ways`
    keep_clear: list[tuple[list[Point], float]] = field(default_factory=list)  # line, half width
    _next: dict[str, int] = field(
        default_factory=lambda: {
            "way": 1000,
            "water": 30000,
            "building": 20000,
            "parking": 40000,
            "bridge": 70000,
            "veg": 60000,
            "tree": 65000,
            "service": 50000,
        }
    )

    def _id(self, kind: str) -> int:
        n = self._next[kind]
        self._next[kind] = n + 1
        return n

    def way(self, points: list[Point], **tags: str) -> Way:
        w = Way(
            self._id("way"), [_r(p) for p in points], {k: v for k, v in tags.items() if v != ""}
        )
        self.ways.append(w)
        return w

    def tag_node(self, at: Point, **tags: str) -> None:
        self.node_tags.append((_r(at), tags))

    def area(self, kind: str, ring: list[Point], **tags: str) -> Area:
        a = Area(self._id(kind), [_r(p) for p in ring], tags)
        {
            "water": self.water,
            "building": self.buildings,
            "parking": self.parking,
            "bridge": self.bridges,
            "veg": self.vegetation_areas,
            "service": self.service_areas,
        }[kind].append(a)
        return a

    def tree(self, at: Point, **tags: str) -> Spot:
        s = Spot(self._id("tree"), _r(at), tags)
        self.trees.append(s)
        return s

    def named(self, name: str) -> list[Way]:
        return [w for w in self.ways if w.tags.get("name") == name]


def _r(p: Point) -> Point:
    return (round(p[0], 3), round(p[1], 3))


# ---------------------------------------------------------------- geometry helpers


def arc(cx: float, cz: float, r: float, a0_deg: float, a1_deg: float) -> list[Point]:
    """Points on a circle from angle a0 to a1 (degrees, 0 = +x east, 90 = +z south), both ends
    included, about STEP_M apart."""
    length = abs(math.radians(a1_deg - a0_deg)) * r
    n = max(2, math.ceil(length / STEP_M))
    out = []
    for i in range(n + 1):
        a = math.radians(a0_deg + (a1_deg - a0_deg) * i / n)
        out.append((cx + r * math.cos(a), cz + r * math.sin(a)))
    return out


def line(a: Point, b: Point, step: float = 0.0) -> list[Point]:
    """A straight run, with intermediate points every `step` metres when step > 0."""
    if step <= 0.0:
        return [a, b]
    n = max(1, math.ceil(math.dist(a, b) / step))
    return [(a[0] + (b[0] - a[0]) * i / n, a[1] + (b[1] - a[1]) * i / n) for i in range(n + 1)]


def chain(*parts: list[Point]) -> list[Point]:
    """Joins runs, dropping a repeated point where one ends where the next begins."""
    out: list[Point] = []
    for part in parts:
        for p in part:
            if out and math.dist(out[-1], p) < 1e-6:
                continue
            out.append(p)
    return out


def offset(points: list[Point], d: float) -> list[Point]:
    """The polyline shifted `d` metres to the right of its direction of travel (x east,
    z south: the right of heading (dx, dz) is (-dz, dx))."""
    out = []
    n = len(points)
    for i, p in enumerate(points):
        a = points[max(i - 1, 0)]
        b = points[min(i + 1, n - 1)]
        dx, dz = b[0] - a[0], b[1] - a[1]
        length = math.hypot(dx, dz) or 1.0
        out.append((p[0] - dz / length * d, p[1] + dx / length * d))
    return out


def rect(x0: float, z0: float, x1: float, z1: float) -> list[Point]:
    return [(x0, z0), (x1, z0), (x1, z1), (x0, z1)]


def _project(p: Point, a: Point, b: Point) -> tuple[float, float]:
    dx, dz = b[0] - a[0], b[1] - a[1]
    l2 = dx * dx + dz * dz
    if l2 == 0.0:
        return 0.0, math.dist(p, a)
    t = ((p[0] - a[0]) * dx + (p[1] - a[1]) * dz) / l2
    return t, math.dist(p, (a[0] + dx * t, a[1] + dz * t))


def insert_vertex(d: District, name: str, p: Point, tolerance: float = 3.0) -> Point:
    """Adds `p` as a vertex of the way named `name` on its nearest segment, so another way can
    share that node. Returns the rounded point."""
    p = _r(p)
    best = None
    for w in d.named(name):
        for i in range(len(w.points) - 1):
            a, b = w.points[i], w.points[i + 1]
            if p in (a, b):
                return p
            t, dist = _project(p, a, b)
            if 0.0 <= t <= 1.0 and dist <= tolerance and (best is None or dist < best[0]):
                best = (dist, w, i + 1)
    if best is None:
        raise ValueError(f"no way named {name} within {tolerance} m of {p}")
    _, w, at = best
    w.points.insert(at, p)
    return p


def split_stop(d: District, junction: Point, stop_at: Point) -> None:
    """Makes `stop_at` a vertex of the street that ends at `junction` (for a stop sign)."""
    junction, stop_at = _r(junction), _r(stop_at)
    for w in d.ways:
        if w.points[0] == junction:
            w.points.insert(1, stop_at)
            return
        if w.points[-1] == junction:
            w.points.insert(len(w.points) - 1, stop_at)
            return
    raise ValueError(f"no street ends at {junction}")


# ---------------------------------------------------------------- the pieces


def build_river(d: District) -> None:
    xs = [-HALF_W + i * 50.0 for i in range(int(2 * HALF_W / 50.0) + 1)]
    top = [(x, river_centre(x) - RIVER_HALF_W) for x in xs]
    bottom = [(x, river_centre(x) + RIVER_HALF_W) for x in reversed(xs)]
    d.area("water", top + bottom, natural="water", water="river", name=RIVER)


def build_greenbelt(d: District) -> None:
    ring = [
        (-HALF_W, TOP_Z),
        (HALF_W, TOP_Z),
        (HALF_W, GREENBELT_TOP),
        (GREENBELT_LEFT, GREENBELT_TOP),
        (GREENBELT_LEFT, GREENBELT_SOUTH),
        (RAIL_LOOP_X, GREENBELT_SOUTH),
        (RAIL_LOOP_X, RAIL_LOOP_SOUTH),
        (HALF_W, RAIL_LOOP_SOUTH),
        (HALF_W, BOTTOM_Z),
        (-HALF_W, BOTTOM_Z),
    ]
    d.area("veg", ring, natural="wood", name="Northbank Woods")


@cache
def plan() -> dict:
    """The approved road plan."""
    return json.loads(ROADS_PATH.read_text(encoding="utf-8"))


def build_roads(d: District) -> None:
    """Every street, ramp and carriageway of the plan, with its signals."""
    for r in plan()["roads"]:
        d.way([tuple(p) for p in r["points"]], **r["tags"], name=r["name"])
    for p in plan()["signals"]:
        at = _r(tuple(p))
        if not any(at in w.points for w in d.ways):
            near = [w.tags["name"] for w in d.ways if _touches(w, at)]
            insert_vertex(d, near[0], at)
        d.tag_node(at, highway="traffic_signals")
    d.access = [
        ("roundabout", (A_WEST, MAIN_AVENUES[1])),
        ("trumpet", (0.0, 475.0)),
        ("cloverleaf", (460.0, 620.0)),
        ("city exits", (500.0, -150.0)),
    ]


def _touches(w: Way, p: Point) -> bool:
    return any(
        -1e-6 <= t <= 1.0 + 1e-6 and dist < 0.01
        for t, dist in (_project(p, a, b) for a, b in zip(w.points, w.points[1:]))
    )


def build_rail(d: District) -> None:
    """The strip for the train (add-rail lays the track the player sees): one closed loop of two
    tracks along the south, up the west side and over the river, with three stations."""
    rail = plan()["rail"]
    for run in rail["track"]:
        up = {"bridge": "yes", "layer": "1"} if run["raised"] else {}
        w = d.way([tuple(p) for p in run["points"]], railway="rail", name="Cross Line", **up)
        d.rail.append(w)
        d.keep_clear.append((w.points, rail["corridor_half_m"]))
    for s in rail["stations"]:
        x0, z0, x1, z1 = s["rect"]
        mid = ((x0 + x1) / 2.0, (z0 + z1) / 2.0)
        w = min(d.rail, key=lambda w: min(math.dist(mid, p) for p in w.points))
        at = min(w.points, key=lambda p: math.dist(mid, p))
        name = f"{TOWN} Station" if s["name"] == "Downtown" else f"{s['name']} Station"
        d.tag_node(at, railway="station", public_transport="station", name=name)
        d.keep_clear.append(([(x0, mid[1]), (x1, mid[1])], (z1 - z0) / 2.0))


def build_bus(d: District) -> None:
    """Stops on Circle Avenue's reserved lane and a bus-only loop at Third Street."""
    a2, s3 = MAIN_AVENUES[1], MAIN_STREETS[2]
    for bx in (-560.0, -420.0, -250.0):
        insert_vertex(d, "Circle Avenue", (bx, a2))
        d.tag_node((bx, a2), highway="bus_stop", public_transport="stop_position", bus="yes")
    busonly = {
        "highway": "service",
        "access": "no",
        "bus": "yes",
        "oneway": "yes",
        "name": "Bus Loop",
    }
    d.way(line((s3, a2 + 60.0), (s3 - 40.0, a2 + 60.0)), **busonly)
    d.way(line((s3 - 40.0, a2 + 60.0), (s3 - 40.0, a2)), **busonly)
    d.way(line((s3, a2), (s3, a2 + 60.0)), **busonly)
    insert_vertex(d, "Third Street", (s3, a2 + 60.0))
    insert_vertex(d, "Circle Avenue", (s3 - 40.0, a2))


def build_bridges(d: District) -> None:
    x = EAST_BRIDGE_X
    ring = rect(x - 6.0, -24.0, x + 6.0, 174.0)
    d.area("bridge", ring, man_made="bridge", name="East Bridge")
    x = MILL_BRIDGE_X
    ring = rect(x - 7.0, 41.0, x + 7.0, 164.0)
    d.area("bridge", ring, man_made="bridge", name="Mill Bridge")


def build_greens(d: District) -> None:
    """Cross Park inside its ring, the greens outside the lap's corners and the river's banks."""
    x0, z0, x1, z1 = PARK
    px0, pz0, px1, pz1 = x0 + 10.0, z0 + 10.0, x1 - 10.0, z1 - 10.0
    d.area("veg", rect(px0, pz0, px1, pz1), leisure="park", name="Cross Park")
    for k, x in enumerate(range(int(px0) + 30, int(px1) - 20, 45)):
        d.tree((x, pz0 + 30.0 + (k % 2) * 25.0), natural="tree", species="Acer saccharum")
    row = [(px0 + 10.0, pz1 - 12.0), (px1 - 10.0, pz1 - 12.0)]
    d.tree_rows.append(Way(d._id("veg"), row, {"natural": "tree_row"}))
    mx, mz = (px0 + px1) / 2.0, (pz0 + pz1) / 2.0
    d.way([(px0, mz), (px1, mz)], highway="path", name="Park Path")
    d.way([(mx, pz0), (mx, pz1)], highway="footway", name="Park Walk")
    for cx, cz in plan()["park_crossings"]:
        # From the park's path end over the ring to the far pavement.
        dx, dz = (cx > mx) - (cx < mx), (cz > mz) - (cz < mz)
        dx, dz = (dx, 0) if abs(cx - mx) > 50.0 else (0, dz)
        inner, outer = (cx - 6.0 * dx, cz - 6.0 * dz), (cx + 6.0 * dx, cz + 6.0 * dz)
        d.way([inner, (cx, cz), outer], highway="footway", footway="crossing")
    # The greens fill the outside of the lap's corners up to the streets round them.
    r = A_CORNER + 14.0
    n, s = A_NORTH + A_CORNER, BANK_Z - A_CORNER
    w, e = A_WEST + A_CORNER, -A_CORNER
    lap = [(w, -588.0), (-632.0, -588.0), (-632.0, n), *arc(w, n, r, 180, 270)]
    d.area("veg", lap, leisure="park", name="Lap Green")
    d.area(
        "veg",
        [*arc(e, n, r, 270, 340), (20.0, -588.0), (e, -588.0)],
        leisure="park",
        name="Tunnel Green",
    )
    front = [(w, -2.0), *arc(w, s, r, 90, 180), (-632.0, s), (-632.0, -2.0)]
    d.area("veg", front, leisure="park", name="Waterfront Park")
    d.area("veg", rect(130.0, -20.0, 285.0, -2.0), leisure="park", name="Riverfront Green")
    clover = [(460.0, 450.0), (625.0, 618.0), (460.0, 790.0), (295.0, 618.0)]
    d.area("veg", clover, landuse="grass", name="Cloverleaf Green")
    bell = [
        (0.0, 320.0),
        (80.0, 400.0),
        (80.0, 450.0),
        (30.0, 500.0),
        (-120.0, 485.0),
        (-120.0, 460.0),
    ]
    d.area("veg", bell, landuse="grass", name="Trumpet Green")
    xs = [-940.0 + 40.0 * i for i in range(48)]
    bank = [(x, river_centre(x) - RIVER_HALF_W - 4.0) for x in xs]
    d.area(
        "veg", [(xs[0], 24.0), (xs[-1], 24.0), *reversed(bank)], landuse="grass", name="North Bank"
    )
    xs = [-1000.0 + 40.0 * i for i in range(53)]
    bank = [(x, river_centre(x) + RIVER_HALF_W + 5.0) for x in xs]
    d.area("veg", [*bank, (xs[-1], 242.0), (xs[0], 242.0)], landuse="grass", name="South Bank")
    # A block of the suburbs given over to a small park, here and there: a walk across it and
    # trees round its edge, open grass in the middle.
    for name, (x0, z0, x1, z1) in plan()["suburb_greens"]:
        d.area("veg", rect(x0, z0, x1, z1), leisure="park", name=name)
        mz = (z0 + z1) / 2.0
        d.way([(x0, mz), (x1, mz)], highway="footway", name=f"{name} Walk")
        for x in range(int(x0) + 8, int(x1) - 4, 16):
            for z in (z0 + 6.0, z1 - 6.0):
                d.tree((float(x), z), natural="tree", species="Acer saccharum")


def build_mews(d: District) -> None:
    """A lane through the middle of each hollow block of downtown residential, from street to
    street, for a row of buildings either side (the dressing's "mews" frontage). Added after
    every other street, so theirs keep their ids."""
    for k, (x, z0, z1) in enumerate(plan()["mews"]):
        d.way(
            [(x, z0), (x, z1)],
            highway="living_street",
            lanes="2",
            maxspeed="20",
            sidewalk="no",
            name=f"{k + 1}{MEWS_SUFFIX}",
        )


def build_city_blocks(d: District) -> None:
    """What fills the wide city blocks (update-city-blocks), as Ottawa's are filled: dead-end inlet
    streets lined with shops, alleys between the rows, a large store, and parking lots with a
    driveway to the street."""
    for name, a, b in plan()["inlets"]:
        d.way([tuple(a), tuple(b)], highway="living_street", lanes="2", maxspeed="20", name=name)
        d.tag_node(tuple(b), noexit="yes")
    for points in plan()["alleys"]:
        d.way([tuple(p) for p in points], highway="service", service="alley", width="5")
    for name, box, tags in plan()["city_buildings"]:
        d.area("building", rect(*box), name=name, **tags)
    for name, box, drive in plan()["city_lots"]:
        d.area("parking", rect(*box), amenity="parking", parking="surface", name=name)
        if drive:
            street, kerb, edge = drive
            insert_vertex(d, street, tuple(kerb))
            d.way([tuple(kerb), tuple(edge)], highway="service", service="driveway")


def build_sidewalks(d: District) -> None:
    """A sidewalk round every downtown block, from the curb to the shopfronts, and crosswalks at
    the traffic lights. Laid after the buildings, which keep off footpaths."""
    streets = [
        LineString(w.points)
        for w in d.ways
        if w.tags.get("highway") in SIDEWALK_STREETS and not {"bridge", "tunnel"} & w.tags.keys()
    ]
    roadway = unary_union([s.buffer(ROADWAY_M, cap_style="flat") for s in streets])
    x0, z0, x1, z1 = DOWNTOWN
    for block in sorted(polygonize(unary_union(streets)), key=lambda b: b.bounds):
        middle = block.centroid
        inner = block.buffer(-SIDEWALK_MID_M, join_style="mitre").simplify(0.05)
        if not (x0 <= middle.x <= x1 and z0 <= middle.y <= z1) or inner.geom_type != "Polygon":
            continue
        # Open where a street runs through the block's edge: the car tunnel's way down.
        walk = inner.normalize().exterior.difference(roadway)
        parts = [walk] if walk.geom_type in ("LineString", "LinearRing") else list(walk.geoms)
        for part in parts:
            points = [(float(x), float(z)) for x, z in part.coords]
            d.way(points, highway="footway", footway="sidewalk", width=str(SIDEWALK_M))
    # The inlet streets: a sidewalk up one side, round the end and back down the other, from the
    # block's own sidewalk to the shopfronts.
    for _, mouth, end in plan()["inlets"]:
        length = math.dist(mouth, end)
        u = ((end[0] - mouth[0]) / length, (end[1] - mouth[1]) / length)
        out, far = INLET_WALK_MID_M, length + INLET_WALK_MID_M
        points = [
            (mouth[0] + u[0] * t - u[1] * side, mouth[1] + u[1] * t + u[0] * side)
            for t, side in ((SIDEWALK_MID_M, out), (far, out), (far, -out), (SIDEWALK_MID_M, -out))
        ]
        d.way(points, highway="footway", footway="sidewalk", width=str(INLET_WALK_M))
    lights = [at for at, t in d.node_tags if t.get("highway") == "traffic_signals"]
    for x, z in sorted(lights):
        if not (x0 <= x <= x1 and z0 <= z <= z1):
            continue
        for w in list(d.ways):
            if (
                w.tags.get("highway") not in SIDEWALK_STREETS
                or {"bridge", "tunnel"} & w.tags.keys()
            ):
                continue
            if (x, z) not in w.points:
                # The stitch pass has not run yet: a street through these lights may lack the vertex.
                for i, (a, b) in enumerate(itertools.pairwise(w.points)):
                    t, off = _project((x, z), a, b)
                    if 0.0 <= t <= 1.0 and off <= SIGNAL_ON_STREET_M:
                        w.points.insert(i + 1, (x, z))
                        break
                else:
                    continue
            i = w.points.index((x, z))
            for k in (i - 1, i + 1):
                if not 0 <= k < len(w.points) or math.dist(w.points[k], (x, z)) < CROSSWALK_M + 1:
                    continue
                length = math.dist(w.points[k], (x, z))
                u = ((w.points[k][0] - x) / length, (w.points[k][1] - z) / length)
                at = (x + u[0] * CROSSWALK_M, z + u[1] * CROSSWALK_M)
                ends = [
                    (at[0] - u[1] * m, at[1] + u[0] * m) for m in (-SIDEWALK_MID_M, SIDEWALK_MID_M)
                ]
                d.way(ends, highway="footway", footway="crossing")


def build_turf_block(d: District) -> None:
    """The gang's turf: the block 8 Lane to 9 Lane, Park Road to Mid Road, cut off by the
    cloverleaf's ramp and the raised highway. Built up so a fight has somewhere to go
    (update-firefight-cover): two alleys cross it, apartments in the north-west, fast food and a
    strip with its lot in the north-east, a pocket park in the south-west, a row and the corner
    store in the south-east."""
    t0, z0, t1, z1 = TURF
    d.turf = rect(t0, z0, t1, z1)
    ax, az = TURF_ALLEY_X, TURF_ALLEY_Z
    alley = {"highway": "service", "service": "alley"}
    for name, at in (
        ("8 Lane", (t0, az)),
        ("9 Lane", (t1, az)),
        ("Park Road", (ax, z0)),
        ("Mid Road", (ax, z1)),
    ):
        insert_vertex(d, name, at)
    d.way(line((t0, az), (ax, az)), **alley, name="Cross Alley")
    d.way(line((ax, az), (t1, az)), **alley, name="Cross Alley")
    d.way(line((ax, z0), (ax, az)), **alley, name="Back Alley")
    d.way(line((ax, az), (ax, z1)), **alley, name="Back Alley")
    # North-west: apartments on Park Road.
    d.area(
        "building",
        rect(t0 + 20.0, z0 + 20.0, t0 + 90.0, z0 + 60.0),
        building="apartments",
        **{"building:levels": "5", "addr:housenumber": "7", "addr:street": "Park Road"},
    )
    # North-east: three fast-food places on Park Road, a strip along 9 Lane, the lot between
    # them reached from the alley.
    for k, cuisine in enumerate(("burger", "pizza", "chicken")):
        x = ax + 10.0 + 28.0 * k
        d.area(
            "building",
            rect(x, z0 + 17.0, x + 11.5, z0 + 33.0),
            building="retail",
            amenity="fast_food",
            cuisine=cuisine,
            **{
                "building:levels": "1",
                "addr:housenumber": str(20 + 2 * k),
                "addr:street": "Park Road",
            },
        )
    d.area(
        "building",
        rect(t1 - 25.0, z0 + 37.0, t1 - 11.0, az - 8.0),
        building="retail",
        shop="variety_store",
        **{"building:levels": "1", "addr:housenumber": "12", "addr:street": "9 Lane"},
    )
    lot = rect(ax + 10.0, z0 + 39.0, t1 - 30.0, az - 8.0)
    d.area(
        "parking", lot, amenity="parking", parking="surface", capacity="30", name="Cross Plaza Lot"
    )
    mid = (ax + 10.0 + t1 - 30.0) / 2.0
    d.way(line((mid, az), (mid, az - 8.0)), highway="service", service="driveway")
    insert_vertex(d, "Cross Alley", (mid, az))
    # South-west: a pocket park with trees.
    px0, pz0, px1, pz1 = t0 + 12.0, az + 12.0, ax - 12.0, z1 - 10.0
    d.area("veg", rect(px0, pz0, px1, pz1), leisure="park", name="Turf Park")
    for k in range(8):
        x = px0 + 8.0 + (px1 - px0 - 16.0) * (k % 4) / 3.0
        z = pz0 + 10.0 + (pz1 - pz0 - 20.0) * (k // 4)
        d.tree((x, z), natural="tree", species="Acer platanoides")
    # South-east: a row of three-storey flats on Mid Road and the corner store.
    for k in range(2):
        x = ax + 12.0 + 26.0 * k
        d.area(
            "building",
            rect(x, az + 13.0, x + 18.0, z1 - 12.0),
            building="apartments",
            **{
                "building:levels": "3",
                "addr:housenumber": str(14 + 2 * k),
                "addr:street": "Mid Road",
            },
        )
    d.area(
        "building",
        rect(t1 - 40.0, z1 - 40.0, t1 - 12.0, z1 - 12.0),
        building="retail",
        shop="convenience",
        name="Corner Store",
        **{"addr:housenumber": "8", "addr:street": "Mid Road"},
    )


def _build_vacant_shop(d: District) -> None:
    """A single-storey shop in the gap between homes across Park Road from the turf."""
    park_road_z = TURF[1]
    d.area(
        "building",
        rect(712.0, park_road_z - 19.0, 721.0, park_road_z - 9.0),
        building="retail",
        shop="vacant",
        **{"building:levels": "1", "addr:street": "Park Road"},
    )
    # A walk from the street to the shop's front, so the lawns' hedges leave the way in open.
    walk_x = (712.0 + 721.0) / 2.0 + 0.95
    # It stops at the kerb: sharing a node with Park Road would renumber the graph.
    d.way([(walk_x, park_road_z - 5.0), (walk_x, park_road_z - 9.0)], highway="footway")


def build_services(d: District) -> None:
    """Police with helipad, hospital with ambulance bay (main city), fire station (city),
    shopfronts, offices, apartments, the garage with an underground entrance, the surface lot."""
    _a1, a2, a3 = MAIN_AVENUES
    s1, s2, s3 = MAIN_STREETS
    police = rect(s1 + 20.0, a2 + 20.0, s1 + 90.0, a2 + 60.0)
    addr_p = {"addr:housenumber": "1", "addr:street": "Circle Avenue"}
    d.area(
        "building",
        police,
        building="yes",
        amenity="police",
        name=f"{TOWN} Police",
        **addr_p,
        **{"building:levels": "3"},
    )
    d.area("service", police, amenity="police", name=f"{TOWN} Police", **addr_p)
    d.area(
        "service",
        rect(s1 + 100.0, a2 + 25.0, s1 + 130.0, a2 + 55.0),
        aeroway="helipad",
        name="Police Pad",
    )
    insert_vertex(d, "Circle Avenue", (s1 + 95.0, a2))
    d.way(
        line((s1 + 95.0, a2), (s1 + 95.0, a2 + 20.0)),
        highway="service",
        service="driveway",
        name="Police Drive",
    )
    hospital = rect(s2 + 20.0, a3 + 30.0, s2 + 110.0, a3 + 100.0)
    addr_h = {"addr:housenumber": "2", "addr:street": "Station Avenue"}
    d.area(
        "building",
        hospital,
        building="hospital",
        amenity="hospital",
        name=f"{TOWN} General",
        **addr_h,
        **{"building:levels": "4"},
    )
    d.area("service", hospital, amenity="hospital", name=f"{TOWN} General", **addr_h)
    d.area(
        "service",
        rect(s2 + 115.0, a3 + 40.0, s2 + 135.0, a3 + 70.0),
        emergency="ambulance_station",
        name="Ambulance Bay",
    )
    insert_vertex(d, "Station Avenue", (s2 + 125.0, a3))
    d.way(
        line((s2 + 125.0, a3), (s2 + 125.0, a3 + 40.0)),
        highway="service",
        service="driveway",
        name="Hospital Drive",
    )
    f0 = FIRE_STREET_X
    fire = rect(f0 + 20.0, a3 + 30.0, f0 + 80.0, a3 + 70.0)
    addr_f = {"addr:housenumber": "3", "addr:street": "Station Avenue"}
    d.area(
        "building",
        fire,
        building="fire_station",
        amenity="fire_station",
        name=f"{TOWN} Fire Hall",
        **addr_f,
    )
    d.area("service", fire, amenity="fire_station", name=f"{TOWN} Fire Hall", **addr_f)
    insert_vertex(d, "Station Avenue", (f0 + 50.0, a3))
    d.way(
        line((f0 + 50.0, a3), (f0 + 50.0, a3 + 30.0)),
        highway="service",
        service="driveway",
        name="Fire Hall Drive",
    )
    for k, x in enumerate(range(int(s2) + 20, int(s3) - 30, 30)):
        d.area(
            "building",
            rect(x, a2 + 12.0, x + 24.0, a2 + 40.0),
            building="retail",
            shop=["bakery", "clothes", "books", "hardware"][k % 4],
            name=["Loaf", "Thread", "Pages", "Bolt"][k % 4] + " Shop",
            **{"addr:housenumber": str(10 + k), "addr:street": "Circle Avenue"},
        )
    for k, x in enumerate((-450.0, -380.0)):  # either side of Weaver Street
        d.area(
            "building",
            rect(x, a3 - 50.0, x + 44.0, a3 - 14.0),
            building="apartments",
            **{
                "building:levels": "8",
                "addr:housenumber": str(30 + k),
                "addr:street": "Station Avenue",
            },
        )
    # Surface lot between Third Street and the vertical, with an aisle and a driveway.
    d.area(
        "parking",
        rect(s3 + 15.0, a3 + 20.0, -30.0, a3 + 90.0),
        amenity="parking",
        parking="surface",
        capacity="40",
        name="Loop Lot",
    )
    aisle_z = a3 + 55.0
    insert_vertex(d, "Third Street", (s3, aisle_z))
    d.way(line((s3, aisle_z), (s3 + 20.0, aisle_z)), highway="service", service="driveway")
    d.way(line((s3 + 20.0, aisle_z), (-35.0, aisle_z)), highway="service", service="parking_aisle")
    # Multi-storey garage with an underground entrance at the end of a ramp off Second Street.
    garage = rect(s1 + 20.0, a3 + 20.0, s1 + 80.0, a3 + 80.0)
    d.area(
        "building",
        garage,
        building="parking",
        parking="multi-storey",
        name="Cross Garage",
        **{"building:levels": "4"},
    )
    d.area(
        "parking",
        garage,
        amenity="parking",
        parking="multi-storey",
        capacity="200",
        name="Cross Garage",
    )
    entrance = (s1 + 100.0, a3 + 50.0)
    insert_vertex(d, "Second Street", (s2, a3 + 50.0))
    d.way(
        line((s2, a3 + 50.0), entrance), highway="service", service="driveway", name="Garage Ramp"
    )
    d.tag_node(entrance, amenity="parking_entrance", parking="underground", name="Cross Garage")


def build_garages(d: District) -> None:
    """The garage kinds Cross Garage doesn't show: a public one under the market hall, with its
    ramp off Potter Street, and a private roll-up door under a block of flats."""
    hall = rect(-308.0, -122.0, -259.0, -58.0)
    tags = {"building:levels": "2", "addr:housenumber": "5", "addr:street": "Second Street"}
    d.area("building", hall, building="retail", shop="supermarket", name="Market Hall", **tags)
    ramp, door = (-245.0, -90.0), (-257.0, -90.0)
    insert_vertex(d, "Potter Street", ramp)
    d.way([ramp, door], highway="service", service="driveway", name="Market Garage Ramp")
    d.tag_node(
        door,
        amenity="parking_entrance",
        parking="underground",
        name="Market Garage",
        capacity="80",
        access="customers",
    )
    flats = rect(325.0, -484.0, 375.0, -458.0)
    tags = {"building:levels": "5", "addr:housenumber": "40", "addr:street": "Terrace Avenue"}
    d.area("building", flats, building="apartments", **tags)
    kerb, door = (350.0, -500.0), (350.0, -485.0)
    insert_vertex(d, "Terrace Avenue", kerb)
    d.way([kerb, door], highway="service", service="driveway")
    d.tag_node(door, amenity="parking_entrance", parking="underground", access="private")


def build_strip_mall(d: District) -> None:
    """A row of shops facing South Road, with the car park behind them."""
    kerb = (577.0, 700.0)
    insert_vertex(d, "South Road", kerb)
    d.way([kerb, (577.0, 748.0)], highway="service", service="parking_aisle")
    lot = rect(572.0, 734.0, 636.0, 766.0)
    d.area("parking", lot, amenity="parking", parking="surface", name="Parade Shops Parking")
    shops = ("convenience", "hairdresser", "laundry", "electronics", "bakery")
    for k, shop in enumerate(shops):
        x = 584.0 + k * 11.6
        tags = {
            "building:levels": "1",
            "addr:housenumber": str(60 + k),
            "addr:street": "South Road",
        }
        d.area("building", rect(x, 712.0, x + 11.6, 730.0), building="retail", shop=shop, **tags)


def build_paths(d: District) -> None:
    """A crossing on Circle Avenue, the riverside cycleway, steps down to it, the
    footbridge beside the crossing, and the underpass under the bank road."""
    a2 = MAIN_AVENUES[1]
    s2 = MAIN_STREETS[1]
    walk = SIDEWALK_MID_M
    d.way(
        line((s2 + 30.0, a2 - walk), (s2 + 30.0, a2 + walk)), highway="footway", footway="crossing"
    )
    bank = lambda x: river_centre(x) - RIVER_HALF_W - 8.0
    xs = [-900.0 + i * 50.0 for i in range(40)]
    d.way([(x, bank(x)) for x in xs], highway="cycleway", name="Riverside Path")
    d.way([(s2 + 12.0, BANK_Z + 6.0), (s2 + 12.0, bank(s2 + 12.0))], highway="steps")
    fx = -60.0
    south = river_centre(fx) + RIVER_HALF_W + 8.0
    d.way(
        [(fx, bank(fx)), (fx, south)],
        highway="footway",
        bridge="yes",
        layer="1",
        name="Cross Footbridge",
    )
    d.way([(fx, south), (fx, 250.0)], highway="footway")
    insert_vertex(d, "River Road", (fx, 250.0))
    # People walk under the bank road, from Arch Street to the river.
    ux = 65.0
    d.way([(90.0, -130.0), (ux, -130.0), (ux, -70.0)], highway="footway", name="Underpass Walk")
    insert_vertex(d, "Arch Street", (90.0, -130.0))
    d.way(
        [(ux, -70.0), (ux, -10.0)],
        highway="footway",
        tunnel="yes",
        layer="-1",
        name="Bank Underpass",
    )
    d.way([(ux, -10.0), (ux, bank(ux))], highway="footway", name="Underpass Walk")


def build_spawn(d: District) -> None:
    """Start line on the vertical straight just north of the centre bridge, heading south; the
    car spawns on the two-way street before the split."""
    d.start_line = ((0.0, -180.0), (0.0, 1.0))
    # In the right-hand lane of the two-way street (heading south, the right is west).
    d.spawn = (-1.75, -340.0, 180.0)


def build(town: str = TOWN) -> District:
    """The whole district; `town` names the station, police, hospital and fire hall."""
    global TOWN
    TOWN = town
    from proving_ground.dressing import build_dressing

    d = District()
    build_river(d)
    build_greenbelt(d)
    build_roads(d)
    build_rail(d)
    build_bridges(d)
    build_bus(d)
    build_services(d)
    build_garages(d)
    build_strip_mall(d)
    build_turf_block(d)
    _build_vacant_shop(d)
    build_greens(d)
    build_paths(d)
    build_mews(d)
    build_city_blocks(d)
    build_dressing(d)
    build_sidewalks(d)
    build_spawn(d)
    stitch(d)
    build_controls(d)
    return d


# ---------------------------------------------------------------- controls and stitching

THROUGH = ("secondary", "tertiary")
STOP_BACK_M = 8.0  # a stop line stands this far short of its junction


def build_controls(d: District) -> None:
    """Where a side street meets a through road it stops; where it meets a roundabout or the
    park's ring it gives way (tagged as OSM does; the importer has no give-way control yet, so
    the game shows none). Junctions with signals have neither. Runs after the stitch pass, so
    every junction is a shared vertex."""
    signals = {at for at, t in d.node_tags if t.get("highway") == "traffic_signals"}
    through: set[Point] = set()
    circular: set[Point] = set()
    for w in d.ways:
        if w.tags.get("junction") == "roundabout" or _on_ring(w):
            circular.update(w.points)
        elif w.tags.get("highway") in THROUGH and "tunnel" not in w.tags:
            through.update(w.points)
    for w in list(d.ways):
        cls = w.tags.get("highway")
        if w.tags.get("junction") == "roundabout" or _on_ring(w):
            continue
        for at in list(w.points):
            if at in signals:
                continue
            if at in circular and cls in (*THROUGH, "residential"):
                _hold(d, w, at, "give_way")
            elif at in through and cls == "residential":
                _hold(d, w, at, "stop")


def _on_ring(w: Way) -> bool:
    x0, z0, x1, z1 = PARK
    return w.tags.get("oneway") == "yes" and all(
        x0 <= p[0] <= x1 and z0 <= p[1] <= z1 for p in w.points
    )


def _hold(d: District, w: Way, at: Point, sign: str) -> None:
    """Puts the sign on each arm of `w` that arrives at `at`, STOP_BACK_M short of it."""
    i = w.points.index(at)
    oneway = w.tags.get("oneway") == "yes"
    for step in (-1, 1):
        j = i + step
        if not 0 <= j < len(w.points) or (oneway and step == 1):
            continue
        back = w.points[j]
        length = math.dist(at, back)
        if length < 2.0 * STOP_BACK_M:
            continue
        t = STOP_BACK_M / length
        p = _r((at[0] + (back[0] - at[0]) * t, at[1] + (back[1] - at[1]) * t))
        w.points.insert(i if step == -1 else i + 1, p)
        # Which end the sign holds: without it the importer guesses from the vertex count.
        d.tag_node(p, highway=sign, direction="forward" if step == -1 else "backward")
        if step == -1:
            i += 1


def _level(w: Way) -> tuple[int, bool]:
    """(layer, separated): a bridge or tunnel way never meets a way on another level."""
    layer = int(w.tags.get("layer", "0"))
    return layer, w.tags.get("bridge") == "yes" or w.tags.get("tunnel") == "yes"


def _motorway(w: Way) -> bool:
    return w.tags.get("highway") in ("motorway", "motorway_link")


def _seg_hit(a: Point, b: Point, c: Point, e: Point) -> Point | None:
    """Where segments ab and ce cross or touch (an end of one lying on the other), or None."""
    r = (b[0] - a[0], b[1] - a[1])
    q = (e[0] - c[0], e[1] - c[1])
    denom = r[0] * q[1] - r[1] * q[0]
    if abs(denom) < 1e-9:
        return None
    w = (c[0] - a[0], c[1] - a[1])
    t = (w[0] * q[1] - w[1] * q[0]) / denom
    u = (w[0] * r[1] - w[1] * r[0]) / denom
    eps = 1e-6
    if -eps <= t <= 1 + eps and -eps <= u <= 1 + eps:
        return _r((a[0] + r[0] * t, a[1] + r[1] * t))
    return None


def _insert_point(w: Way, p: Point) -> None:
    if p in w.points:
        return
    for i in range(len(w.points) - 1):
        t, dist = _project(p, w.points[i], w.points[i + 1])
        if dist < 0.01 and -1e-6 <= t <= 1.0 + 1e-6:
            w.points.insert(i + 1, p)
            return


def stitch(d: District) -> None:
    """Gives every pair of ways that cross or touch at the same level a shared vertex, so the
    importer sees a junction there. Motorways and their links only meet each other (the ramps
    share their nodes by construction), and a bridge or tunnel only meets ways on its layer."""
    ways = d.ways
    hits: list[tuple[Way, Way, Point]] = []
    for i, w1 in enumerate(ways):
        l1, sep1 = _level(w1)
        for w2 in ways[i + 1 :]:
            l2, sep2 = _level(w2)
            if (l1 != l2 or (sep1 and not sep2) or (sep2 and not sep1)) and not (
                w1.points[0] in w2.points
                or w1.points[-1] in w2.points
                or w2.points[0] in w1.points
                or w2.points[-1] in w1.points
            ):
                continue
            if _motorway(w1) != _motorway(w2):
                continue
            box1 = (
                min(p[0] for p in w1.points),
                max(p[0] for p in w1.points),
                min(p[1] for p in w1.points),
                max(p[1] for p in w1.points),
            )
            box2 = (
                min(p[0] for p in w2.points),
                max(p[0] for p in w2.points),
                min(p[1] for p in w2.points),
                max(p[1] for p in w2.points),
            )
            if (
                box1[1] < box2[0] - 1
                or box2[1] < box1[0] - 1
                or box1[3] < box2[2] - 1
                or box2[3] < box1[2] - 1
            ):
                continue
            for a, b in zip(w1.points, w1.points[1:]):
                for c, e in zip(w2.points, w2.points[1:]):
                    hit = _seg_hit(a, b, c, e)
                    if hit is not None:
                        hits.append((w1, w2, hit))
    for w1, w2, p in hits:
        _insert_point(w1, p)
        _insert_point(w2, p)
