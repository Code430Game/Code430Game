"""Building entrances from house hints, storefront bays and nearby streets."""

import math

import pytest

from osm_import.entrances import MappedDoor, build_entrances, entrances_query, mapped_doors
from osm_import.facades import build_facades
from osm_import.garages import Entrance, Garage
from osm_import.osm_data import BBox
from osm_import.projection import Projector
from osm_import.storefronts import Bay, Face
from tests.osm_helpers import BBOX, ll
from tests.test_osm_houses import STREET, _build, _house


def test_terrace_entrances_reuse_the_house_hints_on_the_street_wall():
    row = [_house(i, i * 6, 6, (i + 1) * 6, 18, building="terrace") for i in range(3)]
    result, _, graph = _build(row)
    report = build_entrances(result, graph, [], [], {})
    assert report["entrance_sources"]["house_hint"] == 3
    for building in result.buildings:
        assert building.house["party_walls"]
        assert building.entrance["edge"] not in building.house["party_walls"]
        assert building.entrance["edge"] == building.house["front_edge"]
        assert building.entrance["point"] == building.house["door"]
        assert building.entrance["outward"] == pytest.approx([0, -1], abs=0.01)


def test_corner_building_faces_the_nearest_road_before_a_closer_footway():
    roads = [(1, STREET[0][1], {"highway": "primary"})]
    roads.append((2, [(-7, 0), (-7, 30)], {"highway": "residential"}))
    paths = [(3, [(-2, 22), (16, 22)], {"highway": "footway"})]
    corner = _house(10, -4, 7, 13, 20, building="apartments")
    result, _, graph = _build([corner], roads + paths)
    build_entrances(result, graph, [], [], {})
    [building] = result.buildings
    assert building.entrance["source"] == "street"
    ring = building.rings[0]
    west = min(range(len(ring)), key=lambda i: ring[i][0] + ring[(i + 1) % len(ring)][0])
    assert building.entrance["edge"] == west
    assert building.entrance_road_class == "residential"
    assert building.entrance["point"] == pytest.approx(_midpoint(ring, west), abs=0.01)
    assert building.entrance["outward"] == pytest.approx([-1, 0], abs=0.01)

    result, _, graph = _build([corner], paths)
    build_entrances(result, graph, [], [], {})
    [building] = result.buildings
    assert building.entrance["edge"] == (_front_edge(building.rings[0]) + 2) % 4
    assert building.entrance_road_class == "footway"


@pytest.mark.parametrize(
    ("road_class", "kind", "width", "depth", "shop", "style", "source"),
    [
        ("residential", "yes", 10, 10, False, "house", "place"),
        ("living_street", "yes", 10, 10, False, "house", "place"),
        ("unclassified", "", 10, 10, False, "house", "place"),
        ("primary", "yes", 10, 10, True, "brick_row", "use"),
        ("secondary", "yes", 10, 10, False, "house", "place"),
        ("tertiary", "yes", 40, 10, False, "apartment_block", "place"),
        ("residential", "yes", 4, 5, False, "industrial", "place"),
        ("primary", "yes", 4, 5, True, "industrial", "place"),
        ("primary", "garage", 10, 10, True, "industrial", "use"),
    ],
)
def test_facades_use_the_entrance_street_and_footprint(
    road_class, kind, width, depth, shop, style, source
):
    roads = [(1, STREET[0][1], {"highway": road_class})]
    house = _house(10, -width / 2, 5, width / 2, 5 + depth, building=kind, height="6")
    result, _, graph = _build([house], roads)
    build_entrances(result, graph, [], [], {})
    [building] = result.buildings
    assert building.entrance["source"] == "street"
    assert building.entrance_road_class == road_class
    lat, lon = ll(0, 7)
    pois = [{"lat": lat, "lon": lon, "tags": {"shop": "bakery"}}] if shop else []
    build_facades(result, Projector.for_bbox(BBOX), [], pois, {})
    assert (building.facade["style"], building.facade["source"]) == (style, source)


@pytest.mark.parametrize("subtype", ["alley", "driveway", "parking_aisle"])
def test_street_frontage_wins_over_a_closer_service_road(subtype):
    lane = [(2, [(-20, 17), (20, 17)], {"highway": "service", "service": subtype})]
    house = _house(10, -5, 8, 5, 15, building="apartments")
    result, _, graph = _build([house], STREET + lane)
    build_entrances(result, graph, [], [], {})
    [building] = result.buildings
    assert building.entrance["edge"] == _front_edge(building.rings[0])

    result, _, graph = _build([house], lane)
    build_entrances(result, graph, [], [], {})
    [building] = result.buildings
    assert building.entrance["edge"] == (_front_edge(building.rings[0]) + 2) % 4


def test_apartments_can_face_a_street_50_m_away():
    result, _, graph = _build([_house(10, -5, 50, 5, 62, building="apartments")])
    report = build_entrances(result, graph, [], [], {})
    [building] = result.buildings
    assert building.entrance["edge"] == _front_edge(building.rings[0])
    assert building.entrance["source"] == "street"
    assert report["without_entrance"] == 0


def test_terrace_end_uses_the_clear_part_of_its_least_shared_wall():
    row = [
        _house(10, 0, 6, 26, 26, building="terrace"),
        _house(11, 0, 3, 17, 6, building="terrace"),
        _house(12, -3, 6, 0, 26, building="terrace"),
        _house(13, 0, 26, 26, 29, building="terrace"),
        _house(14, 26, 8, 29, 26, building="terrace"),
    ]
    result, hints, graph = _build(row)
    building = result.buildings[0]
    assert building.id not in hints  # a footprint over 400 m² uses street placement
    build_entrances(result, graph, [], [], {})
    assert building.entrance["source"] == "street"
    assert building.entrance["edge"] == _front_edge(building.rings[0])
    assert 18 < building.entrance["point"][0] < 25


def test_non_house_entrance_avoids_party_wall():
    streets = STREET + [(2, [(-1, 0), (-1, 30)], {"highway": "residential"})]
    row = [_house(i, i * 6, 6, (i + 1) * 6, 18, building="apartments") for i in range(2)]
    result, _, graph = _build(row, streets)
    build_entrances(result, graph, [], [], {})
    building = result.buildings[1]
    assert building.entrance["edge"] == _front_edge(building.rings[0])


def test_entrance_uses_the_unshared_stretch_when_only_part_of_the_wall_is_shared():
    result, _, graph = _build(
        [
            _house(10, -10, 6, 10, 18, building="apartments"),
            _house(11, -5, 3, 5, 6, building="retail"),
        ]
    )
    build_entrances(result, graph, [], [], {})
    building = result.buildings[0]
    assert building.entrance["edge"] == _front_edge(building.rings[0])
    assert abs(building.entrance["point"][0]) > 6


def test_widest_storefront_bay_reserves_the_door_and_the_rest_of_the_bay():
    result, _, graph = _build([_house(10, -10, 5, 10, 11, building="retail")])
    [building] = result.buildings
    ring = building.rings[0]
    front = _front_edge(ring)
    side = (front + 1) % len(ring)

    def bay(edge, count):
        a, c = ring[edge], ring[(edge + 1) % len(ring)]
        # Storefront faces run backwards relative to the building's ring.
        return Bay(Face(building.id, 10, building.kind, 0, c, a, None, 5, True), 0, count)

    narrow, wide = bay(side, 1), bay(front, 2)
    report = build_entrances(result, graph, [narrow, wide], [], {})
    assert building.entrance["source"] == "storefront"
    assert building.entrance["edge"] == front
    assert building.entrance["point"] == pytest.approx(wide.centre, abs=0.01)
    lo, door, hi = [s for s in building.reserved if s[0] == front]
    assert [lo[3], door[3], hi[3]] == ["storefront", "entrance", "storefront"]
    assert lo[2] == door[1] and door[2] == hi[1]
    assert door[2] - door[1] == pytest.approx(1.2)
    assert hi[2] - lo[1] == pytest.approx(wide.width, abs=0.01)
    assert report["reserved_conflicts"] == 1
    _assert_spans_inside_edges(building)


def test_garage_portal_leaves_the_door_in_the_longest_clear_stretch():
    result, _, graph = _build([_house(10, -10, 5, 10, 34, building="commercial")])
    [building] = result.buildings
    ramp = Entrance(20, -1, 0, 4, (0, 1), {}, facade=building.id, ramp=[(-1, 0, 4), (-1, -3, 16)])
    garage = Garage("g0", "garage", None, None, None, None, -3, 0, [], [ramp], None, "none")
    report = build_entrances(result, graph, [], [garage], {})
    [portal, door] = building.reserved
    assert portal[0] == door[0] == building.entrance["edge"]
    assert portal[3] == "garage_portal" and portal[2] - portal[1] == pytest.approx(6.6, abs=0.01)
    assert door[3] == "entrance"
    a, b = _wall(building.rings[0], door[0])
    assert (door[1] + door[2]) / 2 == pytest.approx((portal[2] + math.dist(a, b)) / 2, abs=0.01)
    assert report["reserved_spans"]["garage_portal"] == 1
    assert report["reserved_conflicts"] == 0
    _assert_spans_inside_edges(building)


def test_override_uses_a_ring_edge_and_offset_even_without_a_nearby_street():
    result, _, graph = _build([_house(10, -5, 40, 5, 52, building="house")])
    [building] = result.buildings
    edge = _front_edge(building.rings[0])
    counts = build_entrances(result, graph, [], [], {building.id: {"edge": edge, "offset_m": 2}})
    assert building.entrance["source"] == "override"
    assert building.entrance["edge"] == edge
    a, _ = _wall(building.rings[0], edge)
    assert math.dist(a, building.entrance["point"]) == pytest.approx(2)
    assert counts["entrance_sources"]["override"] == 1
    for offset in (20, 0, 0.5):  # past the wall, or too near its end for the 1.2 m door
        with pytest.raises(ValueError, match="no room for the door"):
            build_entrances(
                result, graph, [], [], {building.id: {"edge": edge, "offset_m": offset}}
            )
    _assert_spans_inside_edges(building)


def test_house_hint_on_a_wall_shared_on_every_side_is_not_used():
    middle = _house(10, 0, 6, 6, 18, building="house")
    around = [
        _house(11, -6, 6, 0, 18, building="house"),
        _house(12, 6, 6, 12, 18, building="house"),
        _house(13, 0, 0, 6, 6, building="house"),
        _house(14, 0, 18, 6, 24, building="house"),
    ]
    result, _, graph = _build([middle, *around])
    build_entrances(result, graph, [], [], {})
    building = next(b for b in result.buildings if b.id == "w10.0")
    assert building.house
    assert building.entrance is None


def test_storefront_door_moves_off_a_garage_portal_in_the_bay():
    result, _, graph = _build([_house(10, -10, 5, 10, 34, building="commercial")])
    [building] = result.buildings
    ring = building.rings[0]
    front = _front_edge(ring)
    a, c = ring[front], ring[(front + 1) % len(ring)]
    bay = Bay(Face(building.id, 10, building.kind, 0, c, a, None, 5, True), 0, 1)
    ramp = Entrance(20, 0, 0, 4, (0, 1), {}, facade=building.id, ramp=[(0, 0, 4), (0, -3, 16)])
    garage = Garage("g0", "garage", None, None, None, None, -3, 0, [], [ramp], None, "none")
    report = build_entrances(result, graph, [bay], [garage], {})
    assert building.entrance["source"] == "storefront"
    [portal] = [s for s in building.reserved if s[3] == "garage_portal"]
    [door] = [s for s in building.reserved if s[3] == "entrance"]
    assert door[0] == portal[0] == front
    assert door[2] - door[1] == pytest.approx(1.2)
    assert door[2] <= portal[1] or door[1] >= portal[2]
    assert report["entrance_sources"]["storefront"] == 1
    _assert_spans_inside_edges(building)


@pytest.mark.parametrize(("kind", "distance"), [("house", 90), ("commercial", 90), ("shed", 40)])
def test_building_without_a_street_in_reach_has_no_entrance(kind, distance):
    result, _, graph = _build([_house(10, -5, distance, 5, distance + 12, building=kind)])
    report = build_entrances(result, graph, [], [], {})
    assert result.buildings[0].entrance is None
    assert result.buildings[0].reserved == []
    assert report["without_entrance"] == 1


def _door(building, side, t=0.5, out=0.0, kind="main", osm_id=1):
    """A mapped door on the projected wall facing `side` (east, west, north or south), a
    fraction t along it and `out` metres outside it."""
    ring = building.rings[0]
    pick = {
        "east": lambda m: -m[0],
        "west": lambda m: m[0],
        "north": lambda m: m[1],
        "south": lambda m: -m[1],
    }[side]
    edge = min(range(len(ring)), key=lambda i: pick(_midpoint(ring, i)))
    (ax, az), (bx, bz) = _wall(ring, edge)
    x, z = ax + (bx - ax) * t, az + (bz - az) * t
    nx, nz = {"east": (1, 0), "west": (-1, 0), "north": (0, -1), "south": (0, 1)}[side]
    return MappedDoor(osm_id, x + nx * out, z + nz * out, kind), edge, [x, z]


def test_mapped_main_door_wins_over_the_house_hint_and_the_street_wall():
    result, _, graph = _build([_house(10, -5, 5, 5, 17, building="house")])
    [building] = result.buildings
    door, edge, point = _door(building, "east")
    report = build_entrances(result, graph, [], [], {}, [door])
    assert building.entrance["source"] == "osm"
    assert building.entrance["edge"] == edge
    assert building.entrance["point"] == pytest.approx(point, abs=0.01)
    assert building.entrance["outward"] == pytest.approx([1, 0], abs=0.02)
    assert building.entrance_road_class == "residential"
    assert report["entrance_sources"]["osm"] == 1
    assert report["entrance_sources"]["house_hint"] == 0
    _assert_spans_inside_edges(building)


def test_main_beats_yes_whatever_the_ids():
    result, _, graph = _build([_house(10, -5, 5, 5, 17, building="apartments")])
    [building] = result.buildings
    yes, _, _ = _door(building, "west", kind="yes", osm_id=1)
    main, _, point = _door(building, "east", kind="main", osm_id=2)
    build_entrances(result, graph, [], [], {}, [yes, main])
    assert building.entrance["point"] == pytest.approx(point, abs=0.01)


@pytest.mark.parametrize("kind", ["emergency", "exit", "staircase", "garage", "service", "no"])
def test_doors_that_are_not_a_way_in_are_ignored(kind):
    raw = {"elements": [{"type": "node", "id": 1, "lat": 0, "lon": 0, "tags": {"entrance": kind}}]}
    assert mapped_doors(raw, Projector.for_bbox(BBOX)) == []


def test_mapped_doors_are_nodes_sorted_by_id():
    lat, lon = ll(0, 0)
    raw = {
        "elements": [
            {"type": "node", "id": 7, "lat": lat, "lon": lon, "tags": {"entrance": "yes"}},
            {"type": "way", "id": 3, "tags": {"entrance": "main"}},
            {"type": "node", "id": 2, "lat": lat, "lon": lon, "tags": {"entrance": "home"}},
        ]
    }
    proj = Projector.for_bbox(BBOX)
    doors = mapped_doors(raw, proj)
    assert [d.osm_id for d in doors] == [2, 7]
    assert (doors[0].x, doors[0].z) == pytest.approx(proj.to_local(lat, lon))


def test_a_door_drawn_just_off_the_wall_snaps_to_it_and_a_far_one_is_ignored():
    result, _, graph = _build([_house(10, -5, 5, 5, 17, building="house")])
    [building] = result.buildings
    near, _, point = _door(building, "east", out=1.0)
    build_entrances(result, graph, [], [], {}, [near])
    assert building.entrance["source"] == "osm"
    assert building.entrance["point"] == pytest.approx(point, abs=0.01)
    far, _, _ = _door(building, "east", out=3.0)
    build_entrances(result, graph, [], [], {}, [far])
    assert building.entrance["source"] == "house_hint"


def test_a_door_at_a_corner_slides_along_the_wall_until_it_fits():
    result, _, graph = _build([_house(10, -5, 5, 5, 17, building="house")])
    [building] = result.buildings
    door, _, _ = _door(building, "east", t=0.01)
    build_entrances(result, graph, [], [], {}, [door])
    assert building.entrance["source"] == "osm"
    [door] = [s for s in building.reserved if s[3] == "entrance"]
    assert door[2] - door[1] == pytest.approx(1.2)
    assert door[1] >= 0
    _assert_spans_inside_edges(building)


def test_a_door_on_a_shared_wall_is_skipped():
    row = [_house(i, i * 6, 6, (i + 1) * 6, 18, building="terrace") for i in range(2)]
    result, _, graph = _build(row)
    door, _, _ = _door(result.buildings[0], "east")
    build_entrances(result, graph, [], [], {}, [door])
    assert [b.entrance["source"] for b in result.buildings] == ["house_hint", "house_hint"]


def test_an_override_beats_a_mapped_door():
    result, _, graph = _build([_house(10, -5, 5, 5, 17, building="house")])
    [building] = result.buildings
    edge = _front_edge(building.rings[0])
    overrides = {building.id: {"edge": edge, "offset_m": 2}}
    door, _, _ = _door(building, "east")
    build_entrances(result, graph, [], [], overrides, [door])
    assert building.entrance["source"] == "override"


def test_a_mapped_door_needs_no_street_in_reach():
    result, _, graph = _build([_house(10, -5, 90, 5, 102, building="commercial")])
    [building] = result.buildings
    door, _, point = _door(building, "north")
    build_entrances(result, graph, [], [], {}, [door])
    assert building.entrance["source"] == "osm"
    assert building.entrance["point"] == pytest.approx(point, abs=0.01)


def test_entrances_query_asks_for_entrance_nodes_in_the_bbox():
    query = entrances_query(BBox(45.0, -75.1, 45.1, -75.0))
    assert 'node["entrance"](45.0,-75.1,45.1,-75.0)' in query
    assert query.endswith("out body;")


def _front_edge(ring):
    return min(range(len(ring)), key=lambda i: ring[i][1] + ring[(i + 1) % len(ring)][1])


def _wall(ring, edge):
    return [[round(n, 2) for n in ring[i]] for i in (edge, (edge + 1) % len(ring))]


def _midpoint(ring, edge):
    return [(a + b) / 2 for a, b in zip(*_wall(ring, edge))]


def _assert_spans_inside_edges(building):
    ring = [[round(n, 2) for n in p] for p in building.rings[0]]
    ends = {}
    for edge, lo, hi, _ in building.reserved:
        assert 0 <= edge < len(ring)
        assert ends.get(edge, 0) <= lo < hi <= math.dist(ring[edge], ring[(edge + 1) % len(ring)])
        ends[edge] = hi
