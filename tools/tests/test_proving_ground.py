"""The Double Cross proving ground generator: deterministic, one of every feature in the
emitted data, the approved road plan, and ways that cross at grade share a node."""

from __future__ import annotations

import json
import math
from collections import Counter, defaultdict
from itertools import pairwise
from pathlib import Path

from shapely import prepare
from shapely.geometry import LineString, Point, Polygon
from shapely.ops import unary_union

from osm_import.facades import SOURCES, STYLES
from proving_ground import dressing, emit, layout
from proving_ground.layout import build

REPO = Path(__file__).resolve().parents[2]
REGION = REPO / "regions" / "proving-ground.json"
INPUTS = REPO / "regions" / "proving-ground"


def test_every_proving_ground_building_has_a_reported_facade():
    pack = REPO / "packs" / "proving-ground"
    buildings = json.loads((pack / "buildings.v0.json").read_text())["buildings"]
    summary = json.loads((pack / "validation_report.json").read_text())["summary"]["buildings"]
    styles = Counter(b["facade"]["style"] for b in buildings)
    sources = Counter(b["facade"]["source"] for b in buildings)
    assert 5 <= len(styles) and styles.keys() <= set(STYLES)
    assert sources.keys() <= set(SOURCES)
    assert summary["facade_styles"] == {style: styles[style] for style in STYLES}
    assert summary["facade_sources"] == {source: sources[source] for source in SOURCES}


# Every feature the district must contain, by the generator's own count.
EMITTED_FEATURES = (
    "signals",
    "stops",
    "bus_stops",
    "bus_lanes",
    "bus_only",
    "oneway_streets",
    "motorway_links",
    "motorway",
    "bridges",
    "footbridges",
    "tunnels",
    "sidewalks",
    "crossings",
    "cycleways",
    "steps",
    "roundabouts",
    "driveways",
    "parking_aisles",
    "kerb_parking",
    "rail",
    "stations",
    "parking_entrances",
    "houses",
    "apartments",
    "shops",
    "offices",
    "surface_lots",
    "garages",
    "police",
    "hospital",
    "fire_station",
    "helipad",
    "ambulance",
    "water",
    "parks",
    "woods",
    "grass",
    "trees",
    "tree_rows",
)


def test_generator_is_deterministic():
    a = emit.osm_payload(build())
    b = emit.osm_payload(build())
    assert json.dumps(a, sort_keys=True) == json.dumps(b, sort_keys=True)
    assert json.dumps(emit.vegetation_payload(build())) == json.dumps(
        emit.vegetation_payload(build())
    )


def test_emitted_data_has_one_of_everything():
    counts = emit.feature_counts(build())
    missing = [f for f in EMITTED_FEATURES if counts.get(f, 0) < 1]
    assert missing == [], f"features absent from the generated district: {missing}"
    assert counts["access_points"] == 4, "roundabout, trumpet, cloverleaf and city exits"
    assert counts["turf_corners"] == 4


def _link(d, name: str):
    """The end points of a ramp, joined up when it is drawn in parts."""
    parts = [w for w in d.ways if w.tags.get("name") == name]
    starts, ends = {w.points[0] for w in parts}, {w.points[-1] for w in parts}
    assert parts and len(starts - ends) == len(ends - starts) == 1, name
    return (starts - ends).pop(), (ends - starts).pop()


def _carriageways(d) -> list[set]:
    """The points of the motorway's two directions (one-way chains)."""
    ways = [w for w in d.ways if w.tags.get("highway") == "motorway"]
    assert all(w.tags.get("oneway") == "yes" for w in ways)
    chains = [set(w.points) for w in ways]
    links = {w.points[0]: w.points[-1] for w in ways}
    groups: list[set] = []
    for w, points in zip(ways, chains, strict=True):
        joined = [g for g in groups if g & {w.points[0], w.points[-1]}]
        for g in joined:
            points |= g
            groups.remove(g)
        groups.append(points)
    assert links
    return groups


def test_every_interchange_serves_both_directions():
    """Each interchange leaves and joins the highway in both directions of travel: ramps off it
    and ramps on to it stand on both sides of the median."""
    d = build()
    on_highway = {p for w in d.ways if w.tags.get("highway") == "motorway" for p in w.points}
    for name, exits, entrances in (
        ("city", ["City Exit", "River Exit"], ["City Entrance", "River Entrance"]),
        ("trumpet", ["West Exit", "Trumpet Loop"], ["West Entrance", "Trumpet Bell"]),
    ):
        for link in exits:
            start, end = _link(d, link)
            assert start in on_highway and end not in on_highway, (name, link)
        for link in entrances:
            start, end = _link(d, link)
            assert start not in on_highway and end in on_highway, (name, link)
    clover = [
        _link(d, f"{kind} {q}") for kind in ("Loop", "Outer") for q in ("NW", "NE", "SW", "SE")
    ]
    assert sum(start in on_highway for start, _ in clover) == 4
    assert sum(end in on_highway for _, end in clover) == 4


def test_streets_match_the_road_plan():
    """Every road of `roads.json` is built with its tags; the generator only adds vertices."""
    d = build()
    built = Counter(w.tags.get("name") for w in d.ways)
    for name, count in Counter(r["name"] for r in layout.plan()["roads"]).items():
        assert built[name] >= count, name
    assert sum(1 for _, t in d.node_tags if t.get("highway") == "traffic_signals") == 11


def test_the_park_ring_runs_counterclockwise_with_give_ways():
    """Seen from above (z south) every side runs counterclockwise, so entrances never cross the
    flow; the streets meeting it give way, and each side has a marked crossing."""
    d = build()
    x0, z0, x1, z1 = layout.PARK
    ring = [w for w in d.ways if w.tags.get("highway") == "tertiary" and layout._on_ring(w)]
    assert {w.tags["name"] for w in ring} == {"2 Lane", "Park Road", "1 Lane", "Mid Road"}
    cx, cz = (x0 + x1) / 2.0, (z0 + z1) / 2.0
    for w in ring:
        assert w.tags["lanes"] == "2"
        for a, b in pairwise(w.points):
            turn = (a[0] - cx) * (b[1] - cz) - (a[1] - cz) * (b[0] - cx)
            assert turn < 0.0, w.tags["name"]
    gives = [at for at, t in d.node_tags if t.get("highway") == "give_way"]
    near = [p for p in gives if x0 - 9 <= p[0] <= x1 + 9 and z0 - 9 <= p[1] <= z1 + 9]
    assert len(near) >= 4
    on_ring = {p for w in ring for p in w.points}
    walks = [w for w in d.ways if w.tags.get("footway") == "crossing" and set(w.points) & on_ring]
    assert len(walks) == 4


def test_the_rail_strip_and_jump_line_are_clear():
    """No building stands in the railway's strip, and nothing spans the roundabout's jump line."""
    d = build()
    half = layout.plan()["rail"]["corridor_half_m"]
    track = [seg for w in d.rail for seg in pairwise(w.points)]
    for a in d.buildings:
        for p in a.ring:
            assert min(dressing._seg_dist(p, *seg) for seg in track) >= half, a.tags
    jump = layout.plan()["jump"]
    (x, za), (_, zb) = jump["line"]
    for w in d.ways:
        if w.tags.get("bridge") == "yes" and "highway" in w.tags:
            assert not any(
                abs(p[0] - x) < jump["half_width_m"] and zb <= p[1] <= za for p in w.points
            ), w.tags
    stations = {t["name"] for _, t in d.node_tags if t.get("railway") == "station"}
    assert stations == {"Double Cross Station", "Parade West Station", "Parade East Station"}


def test_ways_that_cross_at_grade_share_a_node():
    """The stitch pass: any two same-level ways whose segments cross have the crossing as a
    vertex of both, and nothing meets the motorway at grade except its own links."""
    d = build()
    points = {w.id: set(w.points) for w in d.ways}
    motorway = {w.id for w in d.ways if w.tags.get("highway") in ("motorway", "motorway_link")}
    for w1 in d.ways:
        for w2 in d.ways:
            if w2.id <= w1.id:
                continue
            same_level = w1.tags.get("layer", "0") == w2.tags.get("layer", "0") and (
                (w1.tags.get("bridge") == "yes") == (w2.tags.get("bridge") == "yes")
            )
            if not same_level or ((w1.id in motorway) != (w2.id in motorway)):
                continue
            for a, b in zip(w1.points, w1.points[1:], strict=False):
                for c, e in zip(w2.points, w2.points[1:], strict=False):
                    hit = _proper_crossing(a, b, c, e)
                    if hit is not None:
                        assert hit in points[w1.id] and hit in points[w2.id], (
                            w1.tags.get("name"),
                            w2.tags.get("name"),
                            hit,
                        )


def _proper_crossing(a, b, c, e):
    r = (b[0] - a[0], b[1] - a[1])
    q = (e[0] - c[0], e[1] - c[1])
    denom = r[0] * q[1] - r[1] * q[0]
    if abs(denom) < 1e-9:
        return None
    w = (c[0] - a[0], c[1] - a[1])
    t = (w[0] * q[1] - w[1] * q[0]) / denom
    u = (w[0] * r[1] - w[1] * r[0]) / denom
    if 1e-3 < t < 1 - 1e-3 and 1e-3 < u < 1 - 1e-3:
        return (round(a[0] + r[0] * t, 3), round(a[1] + r[1] * t, 3))
    return None


def test_committed_inputs_match_the_generator(tmp_path: Path):
    """What is committed under regions/ is exactly what the generator writes today."""
    out = tmp_path / "proving-ground"
    emit.write_all(build(), out, tmp_path / "proving-ground.json")
    for path in sorted(INPUTS.glob("*.json")):
        fresh = (out / path.name).read_text(encoding="utf-8")
        assert fresh == path.read_text(encoding="utf-8"), (
            f"{path.name} is stale; run scripts/regen-proving-ground.sh"
        )
    assert (tmp_path / "proving-ground.json").read_text(encoding="utf-8") == REGION.read_text(
        encoding="utf-8"
    )


# ------------------------------------------------ dressing (update-proving-ground-dressing)

# Minimum counts the dressed district must reach, by the generator's own tags.
DRESSING_MINIMUMS = {
    "house": 450,
    "semidetached_house": 270,  # dealt by chance: a changed street re-deals them
    "terrace": 700,
    "retail": 350,
    "apartments": 350,
    "office": 60,
    "warehouse": 20,
}


def _building_counts(d: layout.District) -> dict[str, int]:
    counts: dict[str, int] = {}
    for a in d.buildings:
        kind = a.tags.get("building", "yes")
        counts[kind] = counts.get(kind, 0) + 1
    return counts


def test_dressing_puts_buildings_on_every_grid():
    d = build()
    counts = _building_counts(d)
    short = {
        k: counts.get(k, 0) for k, need in DRESSING_MINIMUMS.items() if counts.get(k, 0) < need
    }
    assert short == {}, f"below the dressing minimums: {short}"
    roundabout = (layout.A_WEST, layout.MAIN_AVENUES[1])
    towers = []
    for a in d.buildings:
        if int(a.tags.get("building:levels", "0")) < 10:
            continue
        cx = sum(p[0] for p in a.ring) / len(a.ring)
        cz = sum(p[1] for p in a.ring) / len(a.ring)
        if math.dist((cx, cz), roundabout) < dressing.TOWER_RADIUS_M + 40.0:
            towers.append(a)
    assert 3 <= len(towers) <= dressing.TOWER_COUNT, "a few towers near the roundabout"
    yard = [t for t in d.trees if t.tags.get("denotation") == "garden"]
    assert len(yard) >= 400, "a yard tree behind the detached houses"
    assert len(d.tree_rows) >= 20, "tree rows on the avenues and the bank road"
    assert sum(1 for w in d.ways if w.tags.get("service") == "driveway") >= 180


def test_dressing_keeps_off_roads_banks_greenbelt_park_and_turf():
    """Every dressed footprint clears the roads, the river band, the greenbelt, the park and
    the turf, judged by the same geometry the pass used, rebuilt from the streets alone."""
    d = build()
    streets = layout.District()
    streets.ways = [w for w in d.ways if w.tags.get("service") != "driveway"]
    streets.vegetation_areas = d.vegetation_areas
    streets.turf = d.turf
    ex = dressing._Exclusions(streets)
    placed = [
        a
        for a in d.buildings
        if a.tags.get("addr:housenumber", "0").isdigit()
        and int(a.tags.get("addr:housenumber", "0")) >= 200
    ]
    assert len(placed) > 1500
    for a in placed:
        # 5 cm in: a corner may touch a park's edge line.
        inside = Polygon(a.ring).buffer(-0.05, join_style="mitre")
        assert not ex.rejects(list(inside.exterior.coords)[:-1]), a.tags


def test_town_name_is_a_parameter():
    d = build("Lintport")
    names = {a.tags.get("name", "") for a in d.service_areas}
    assert "Lintport Police" in names and "Lintport General" in names
    assert any(t.get("name") == "Lintport Station" for _, t in d.node_tags)
    d = build()
    assert any(t.get("name") == "Double Cross Station" for _, t in d.node_tags)


# ------------------------------------------------ density (fix/proving-ground-density)


def test_streets_are_built_up():
    """The human: "a lot of open space in the grid". Share of each area's street frontage with a
    building within 25 m of the kerb, where the plan puts buildings at all."""
    d = build()
    centres = defaultdict(list)
    for a in d.buildings:
        for i, p in enumerate(a.ring):
            q = a.ring[(i + 1) % len(a.ring)]
            for t in (0.0, 0.5):
                c = (p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t)
                centres[(int(c[0] // 25), int(c[1] // 25))].append(c)
    built, total = Counter(), Counter()
    for w in d.ways:
        cls = w.tags.get("highway")
        if cls not in dressing.FRONT_M or w.tags.get("bridge") or w.tags.get("tunnel"):
            continue
        walk = dressing._Walk(w.points)
        for k in range(int(walk.length // 10)):
            at, u = walk.frame(5.0 + 10.0 * k, 4.0)
            for side in (1.0, -1.0):
                n = (-u[1] * side, u[0] * side)
                if dressing.frontage(w.tags.get("name", ""), cls, at, n) == "none":
                    continue
                p = (at[0] + n[0] * 16.0, at[1] + n[1] * 16.0)
                cx, cz = int(p[0] // 25), int(p[1] // 25)
                near = (
                    c
                    for x in (cx - 1, cx, cx + 1)
                    for z in (cz - 1, cz, cz + 1)
                    for c in centres[(x, z)]
                )
                zone = dressing.zone_of(at)
                total[zone] += 1
                built[zone] += any(math.dist(c, p) < 14.0 for c in near)
    shares = {zone: built[zone] / total[zone] for zone in total}
    assert set(shares) == {"main", "west", "city", "south"}
    assert min(shares.values()) >= 0.55, shares


def test_streets_keep_out_of_services_park_and_turf():
    d = build()
    park = next(a for a in d.vegetation_areas if a.tags.get("name") == "Cross Park")
    keep_out = [dressing._bbox(d.turf), dressing._bbox(park.ring)] + [
        dressing._bbox(a.ring) for a in d.service_areas + d.parking
    ]
    for w in d.ways:
        if w.tags.get("highway") not in dressing.FRONT_M or w.tags.get("tunnel"):
            continue
        for a, b in pairwise(w.points):
            mid = ((a[0] + b[0]) / 2.0, (a[1] + b[1]) / 2.0)
            for box in keep_out:
                assert not (box[0] < mid[0] < box[2] and box[1] < mid[1] < box[3]), (
                    w.tags.get("name"),
                    mid,
                )


def test_the_turf_block_is_built_up_with_alleys_fast_food_a_lot_and_a_park():
    """update-firefight-cover 2.1: the gang's turf is a block with cover, not open ground."""
    d = build()
    x0 = min(p[0] for p in d.turf)
    x1 = max(p[0] for p in d.turf)
    z0 = min(p[1] for p in d.turf)
    z1 = max(p[1] for p in d.turf)

    def inside(p, margin=0.5):
        return x0 - margin <= p[0] <= x1 + margin and z0 - margin <= p[1] <= z1 + margin

    def centre(ring):
        return (sum(p[0] for p in ring) / len(ring), sum(p[1] for p in ring) / len(ring))

    alleys = {
        w.tags.get("name")
        for w in d.ways
        if w.tags.get("service") == "alley" and all(inside(p) for p in w.points)
    }
    assert len(alleys) >= 2
    food = [
        a for a in d.buildings if a.tags.get("amenity") == "fast_food" and inside(centre(a.ring))
    ]
    assert len(food) >= 3
    assert any(inside(centre(a.ring)) for a in d.parking)
    parks = [
        a for a in d.vegetation_areas if a.tags.get("leisure") == "park" and inside(centre(a.ring))
    ]
    assert parks
    px0 = min(p[0] for p in parks[0].ring)
    px1 = max(p[0] for p in parks[0].ring)
    pz0 = min(p[1] for p in parks[0].ring)
    pz1 = max(p[1] for p in parks[0].ring)
    trees = [t for t in d.trees if px0 <= t.at[0] <= px1 and pz0 <= t.at[1] <= pz1]
    assert len(trees) >= 4
    homes = [a for a in d.buildings if inside(centre(a.ring))]
    assert len(homes) >= 6


def test_vacant_shop_is_across_park_road_from_the_turf_block() -> None:
    """The district provides a street-level For Lease shop beside the turf block."""
    d = build()
    turf_west, turf_north, turf_east, _ = dressing._bbox(d.turf)
    vacant_shops = [
        a
        for a in d.buildings
        if a.tags.get("shop") == "vacant" and a.tags.get("addr:street") == "Park Road"
    ]
    assert vacant_shops
    shop = vacant_shops[0]
    west, _, east, south = dressing._bbox(shop.ring)
    assert shop.tags["building"] == "retail"
    assert shop.tags["building:levels"] == "1"
    assert turf_west <= west < east <= turf_east
    assert 0.0 < turf_north - south <= 15.0


def test_inlet_streets_add_shops_inside_a_block_and_leave_its_outside_built():
    d = build()
    for name, a, b in layout.plan()["inlets"]:
        lane = LineString([a, b])
        shops = [x for x in d.buildings if x.tags.get("addr:street") == name]
        assert all(x.tags.get("shop") for x in shops)
        north = sum(1 for x in shops if Polygon(x.ring).centroid.y < a[1])
        assert min(north, len(shops) - north) >= 3, name
        assert max(Polygon(x.ring).distance(lane) for x in shops) < 10.0
    # The block Weaver Court goes into keeps its shops on Station Avenue.
    outside = [
        x
        for x in d.buildings
        if x.tags.get("addr:street") == "Station Avenue"
        and Polygon(layout.rect(-780.0, -430.0, -700.0, -400.0)).contains(Polygon(x.ring))
    ]
    assert len(outside) >= 4


def test_city_lots_have_a_way_in_and_no_building_on_them():
    d = build()
    buildings = [Polygon(b.ring) for b in d.buildings if b.tags.get("name") != "Cross Garage"]
    drives = [LineString(w.points) for w in d.ways if w.tags.get("highway") in LOT_WAYS]
    for name, box, _ in layout.plan()["city_lots"]:
        lot = Polygon(layout.rect(*box))
        assert not any(lot.buffer(-0.1).intersects(b) for b in buildings), name
        assert any(lot.distance(w) < 0.1 for w in drives), name


LOT_WAYS = ("service", "living_street")
HOLLOW_M = 15.0  # a circle of this radius with nothing in it is a hollow


def test_no_block_west_of_the_loop_has_a_hollow_middle():
    d = build()
    streets = [LineString(w.points).buffer(8.0) for w in d.ways if w.tags.get("highway") in STREETS]
    filled = [Polygon(a.ring) for a in (*d.buildings, *d.parking)]
    ground = Polygon(layout.rect(-955.0, -590.0, -645.0, 0.0)).difference(
        unary_union([*streets, *filled])
    )
    hollow = ground.buffer(-HOLLOW_M)
    assert hollow.is_empty, hollow.representative_point().wkt


STREETS = ("secondary", "tertiary", "residential", "living_street", "service")


BESIDE_M = 20.0  # past the platforms' ends


def test_shops_face_the_downtown_station():
    station = next(s for s in layout.plan()["rail"]["stations"] if s["name"] == "Downtown")
    _, z0, _, z1 = station["rect"]
    facing = [
        b
        for b in build().buildings
        if b.tags.get("addr:street") == station["street"]
        and b.tags.get("shop")
        and z0 - BESIDE_M <= sum(p[1] for p in b.ring) / len(b.ring) <= z1 + BESIDE_M
    ]
    assert len(facing) >= 3


def test_downtown_shops_stand_at_a_sidewalk():
    d = build()
    walks = unary_union(
        [
            LineString(w.points).buffer(float(w.tags["width"]) / 2.0, cap_style="flat")
            for w in d.ways
            if w.tags.get("footway") == "sidewalk"
        ]
    )
    roads = unary_union(
        [
            LineString(w.points)
            for w in d.ways
            if w.tags.get("highway") in MAIN and "tunnel" not in w.tags
        ]
    )
    shops = [
        Polygon(b.ring)
        for b in d.buildings
        if b.tags.get("addr:street") in ("Station Avenue", "Circle Avenue") and b.tags.get("shop")
    ]
    downtown = [s for s in shops if s.centroid.x < -20.0]
    assert len(downtown) > 60
    assert all(s.distance(walks) < 2.5 for s in downtown)
    assert walks.distance(roads) > 3.4, "no sidewalk on the roadway"


MAIN = ("secondary", "tertiary")


VEHICLES = Path(__file__).parents[2] / "game" / "actors" / "vehicles" / "vehicles.v0.json"


def _turns_round(dims: dict, steer: float, start: tuple, walls, most_moves: int) -> int | None:
    """Fewest forward or backward moves for a vehicle standing at `start` (x, z, heading) to face
    the other way without touching a wall, or None. A breadth-first search over full-lock arcs."""
    radius = dims["wheelbase_m"] / math.tan(steer)
    nose = dims["wheelbase_m"] + dims["front_overhang_m"]
    tail, half = nose - dims["length_m"], dims["width_m"] / 2.0 + 0.1
    prepare(walls)

    def clear(x: float, z: float, a: float) -> bool:
        c, s = math.cos(a), math.sin(a)
        body = [(nose, half), (nose, -half), (tail, -half), (tail, half)]
        return not walls.intersects(
            Polygon([(x + f * c - r * s, z + f * s + r * c) for f, r in body])
        )

    step = 0.4  # metres driven between checks
    seen: set[tuple[int, int, int]] = set()
    states = [start]
    for move in range(1, most_moves + 1):
        arrived = []
        for state in states:
            for way in (step, -step):
                for lock in (1.0, -1.0, 0.0):
                    x, z, a = state
                    for _ in range(int(math.pi * radius / step)):
                        x, z = x + way * math.cos(a), z + way * math.sin(a)
                        a += lock * way / radius
                        if not clear(x, z, a):
                            break
                        turned = abs(math.remainder(a - start[2], math.tau))
                        if turned > math.radians(170):
                            return move
                        if lock == 0.0 and math.dist((x, z), state[:2]) > 25.0:
                            break
                        key = (round(x), round(z), round(math.degrees(a) / 8.0))
                        if key not in seen:
                            seen.add(key)
                            arrived.append((x, z, a))
        states = arrived
    return None


def test_every_car_and_truck_can_turn_round_in_the_inlet_streets():
    d = build()
    buildings = [Polygon(b.ring) for b in d.buildings]
    catalogue = json.loads(VEHICLES.read_text(encoding="utf-8"))["vehicles"]
    for name, mouth, end in layout.plan()["inlets"]:
        near = LineString([mouth, end]).buffer(60.0)
        walls = unary_union([b for b in buildings if b.intersects(near)])
        heading = math.atan2(end[1] - mouth[1], end[0] - mouth[0])
        back = 14.0  # stopped short of the end, in the right-hand lane
        x = end[0] - back * math.cos(heading) - 1.75 * math.sin(heading)
        z = end[1] - back * math.sin(heading) + 1.75 * math.cos(heading)
        for v in catalogue:
            if v["id"] == "bus":
                continue  # no bus runs here
            steer = v["steer_max_rad"]
            moves = _turns_round(v["dims"], steer, (x, z, heading), walls, 5)
            assert moves is not None, f"{v['id']} cannot turn round in {name}"
            if v["id"] in ("sedan", "hatchback", "suv", "taxi", "police"):
                assert moves <= 3, f"{v['id']} needs {moves} moves in {name}"


def test_inlet_streets_have_a_sidewalk_on_both_sides():
    d = build()
    walks = unary_union(
        [
            LineString(w.points).buffer(float(w.tags["width"]) / 2.0, cap_style="flat")
            for w in d.ways
            if w.tags.get("footway") == "sidewalk"
        ]
    )
    for name, mouth, end in layout.plan()["inlets"]:
        street = LineString([mouth, end])
        for side in (5.0, -5.0):
            beside = street.offset_curve(side)
            # All of it but the main street the inlet opens on.
            assert beside.intersection(walks).length > beside.length - 4.0, name


def test_no_downtown_building_stands_on_a_sidewalk():
    d = build()
    walks = unary_union(
        [
            LineString(w.points).buffer(float(w.tags["width"]) / 2.0, cap_style="flat")
            for w in d.ways
            if w.tags.get("footway") == "sidewalk"
        ]
    )
    # A straight-sided building on a curve may reach a hand's breadth over it.
    over = [b.tags for b in d.buildings if Polygon(b.ring).intersection(walks).area > 1.0]
    assert not over, over[:3]


def test_every_side_of_a_downtown_light_has_a_crosswalk():
    d = build()
    x0, z0, x1, z1 = layout.DOWNTOWN
    walks = [LineString(w.points) for w in d.ways if w.tags.get("footway") == "crossing"]
    reach = layout.CROSSWALK_M
    missing = []
    for at in [p for p, t in d.node_tags if t.get("highway") == "traffic_signals"]:
        if not (x0 <= at[0] <= x1 and z0 <= at[1] <= z1):
            continue
        for w in d.ways:
            tags = w.tags
            if (
                tags.get("highway") not in layout.SIDEWALK_STREETS
                or {"bridge", "tunnel"} & tags.keys()
            ):
                continue
            street = LineString(w.points)
            if street.distance(Point(at)) > 0.05:
                continue
            here = street.project(Point(at))
            for s in (here - reach, here + reach):
                if 0.0 < s - 1.0 and s + 1.0 < street.length:
                    arm = street.interpolate(s)
                    if not any(c.distance(arm) < 1.0 for c in walks):
                        missing.append((at, tags.get("name")))
    assert not missing, missing
