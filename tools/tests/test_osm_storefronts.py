"""Storefronts from the map (add-shop-signs 1.1-1.3)."""

import json
from pathlib import Path
from types import SimpleNamespace

import jsonschema

from osm_import.storefronts import (
    bay_count,
    bay_seed,
    build_storefronts,
    chain_of,
    classify,
    storefronts_query,
)

SCHEMA = Path(__file__).resolve().parents[2] / "docs/pack-format/storefronts.schema.v0.json"
DEFAULTS = {"single_bay_below_m": 12.0, "bay_min_m": 6.0, "bay_max_m": 10.0, "bay_target_m": 8.0}


class FlatProjector:
    """1 degree = 100,000 m on both axes, z south."""

    frame = SimpleNamespace(origin_easting=445000.0, origin_northing=5030000.0)

    def to_local(self, lat: float, lon: float) -> tuple[float, float]:
        return lon * 1e5, -lat * 1e5

    def bbox_local(self, bbox) -> tuple[float, float, float, float]:
        return -1e9, -1e9, 1e9, 1e9


def _street(name, a, b, road_class="secondary", way=1):
    return SimpleNamespace(
        name=name,
        road_class=road_class,
        tunnel=False,
        osm_way_id=way,
        polyline=[(a[0], 0.0, a[1]), (b[0], 0.0, b[1])],
    )


def _graph(*edges, pedestrian=()):
    return SimpleNamespace(
        edges={f"e{i}": e for i, e in enumerate(edges)}, nodes={}, pedestrian=list(pedestrian)
    )


def _square(cx, cz, half):
    return [
        (cx - half, cz - half),
        (cx + half, cz - half),
        (cx + half, cz + half),
        (cx - half, cz + half),
    ]


def _buildings(*specs):
    """(id, centre x, centre z, half size[, kind]) -> a buildings result stand-in."""
    out = []
    for n, spec in enumerate(specs):
        bid, cx, cz, half = spec[:4]
        kind = spec[4] if len(spec) > 4 else "commercial"
        out.append(
            SimpleNamespace(id=bid, osm_id=1000 + n, kind=kind, rings=[_square(cx, cz, half)])
        )
    return SimpleNamespace(buildings=out)


def _node(nid, x, z, tags):
    return {"type": "node", "id": nid, "lat": -z / 1e5, "lon": x / 1e5, "tags": tags}


def _run(elements, graph, buildings, rules=None):
    return build_storefronts({"elements": elements}, None, FlatProjector(), graph, buildings, rules)


BANK = _graph(_street("Bank Street", (-200.0, 0.0), (400.0, 0.0)))


def test_categories_and_vacant_shops_never_read_the_name():
    assert classify({"amenity": "cafe", "name": "Real Café"}) == ("cafe", "mapped")
    assert classify({"shop": "hairdresser"}) == ("hair_beauty", "mapped")
    assert classify({"shop": "something_new"}) == ("shop", "mapped")
    assert classify({"shop": "vacant"}) == ("shop", "vacant")
    assert classify({"disused:shop": "bakery"}) == ("bakery", "vacant")
    assert classify({"amenity": "school"}) is None
    assert chain_of({"brand": "Big Chain", "brand:wikidata": "Q175106"}) == "Q175106"
    assert chain_of({"brand": "Big Chain"}) is None
    assert chain_of({"brand:wikidata": "not-an-id"}) is None
    q = storefronts_query(SimpleNamespace(overpass=lambda: "1,2,3,4"))
    assert 'nwr["disused:shop"]' in q and "dentist" in q and 'landuse"="retail"' in q


def test_bays_are_6_to_10_m_from_12_m_up_and_one_below():
    assert bay_count(5.0, DEFAULTS) == 1
    assert bay_count(11.0, DEFAULTS) == 1
    for tenth in range(120, 2000):
        length = tenth / 10
        width = length / bay_count(length, DEFAULTS)
        assert 6.0 <= width <= 10.0, (length, width)
    assert bay_count(40.0, DEFAULTS) == 5
    assert bay_count(20.0, DEFAULTS) == 3, "6.67 m is nearer 8 m than 10 m"


def test_a_strip_fills_between_shops_and_quiet_stretches_stay_quiet():
    buildings = _buildings(
        ("a", 0.0, 15.0, 8.0),  # café
        ("b", 20.0, 15.0, 8.0),  # nothing mapped: between the café and the bakery
        ("c", 40.0, 15.0, 8.0),  # bakery
        ("d", 300.0, 15.0, 8.0),  # far down the street
        ("e", 20.0, -15.0, 8.0),  # across the street
        ("h", 60.0, 15.0, 8.0, "house"),  # a house past the bakery
    )
    shops = [
        _node(1, 0.0, 15.0, {"amenity": "cafe", "name": "Real Name Café", "brand:wikidata": "Q1"}),
        _node(2, 40.0, 15.0, {"shop": "bakery", "name": "Real Name Bakery"}),
    ]
    res = _run(shops, BANK, buildings)
    by_building: dict[str, list] = {}
    for b in res.bays:
        by_building.setdefault(b.face.building, []).append(b)
    assert sorted(by_building) == ["a", "b", "c"]
    assert {b.kind for b in by_building["b"]} == {"filler"}
    assert {b.category for b in by_building["b"]} <= {"cafe", "bakery"}
    cafe = [b for b in by_building["a"] if b.kind == "mapped"]
    assert len(cafe) == 1 and cafe[0].category == "cafe" and cafe[0].chain == "Q1"
    doc = res.to_dict()
    jsonschema.validate(doc, json.loads(SCHEMA.read_text(encoding="utf-8")))
    text = json.dumps(doc)
    assert "Real Name" not in text
    assert {b["street"] for b in doc["bays"]} == {"Bank Street"}


def test_a_retail_area_fills_without_mapped_shops():
    buildings = _buildings(("m", 0.0, 15.0, 8.0))
    area = {
        "type": "way",
        "id": 9,
        "tags": {"landuse": "retail"},
        "geometry": [{"lat": -z / 1e5, "lon": x / 1e5} for x, z in _square(0.0, 15.0, 30.0)],
    }
    res = _run([area], BANK, buildings)
    assert res.bays and {b.kind for b in res.bays} == {"filler"}


def test_more_shops_than_bays_split_the_face_and_are_reported():
    buildings = _buildings(("s", 0.0, 10.0, 4.0))  # an 8 m face: one bay
    shops = [_node(n, -3.0 + n * 2.0, 10.0, {"shop": "clothes"}) for n in range(3)]
    res = _run(shops, BANK, buildings)
    assert [b.kind for b in res.bays] == ["mapped"] * 3
    assert res.narrow_faces == ["s/0"] or len(res.narrow_faces) == 1
    assert res.counts()["narrow_faces"] == 1


def test_a_shop_whose_front_is_partly_covered_keeps_its_place():
    # A small building stands before one end of the shop's front; the rest is open to the street.
    buildings = _buildings(("p", 0.0, 15.0, 8.0), ("kiosk", -5.0, 5.5, 1.0))
    res = _run([_node(1, 0.0, 15.0, {"amenity": "restaurant"})], BANK, buildings)
    assert res.unplaced == 0
    assert [b.face.building for b in res.bays] == ["p"]


def test_a_set_back_shop_uses_the_face_nearest_a_street():
    buildings = _buildings(("p", 0.0, 50.0, 8.0))  # north face 42 m from the street
    res = _run([_node(1, 0.0, 50.0, {"amenity": "restaurant"})], BANK, buildings)
    assert len(res.bays) == 1
    bay = res.bays[0]
    assert bay.face.a[1] == bay.face.b[1] == 42.0, "the north face, the one nearest Bank Street"
    assert res.fallback_faces == 1


def test_a_shop_with_no_building_is_counted_not_placed():
    res = _run([_node(1, 0.0, 500.0, {"shop": "kiosk"})], BANK, _buildings(("x", 0.0, 15.0, 8.0)))
    assert res.bays == [] and res.unplaced == 1


def test_seeds_are_the_same_on_every_export():
    buildings = _buildings(("a", 0.0, 15.0, 8.0), ("b", 20.0, 15.0, 8.0), ("c", 40.0, 15.0, 8.0))
    shops = [_node(1, 0.0, 15.0, {"amenity": "cafe"}), _node(2, 40.0, 15.0, {"amenity": "bar"})]
    first = _run(shops, BANK, buildings).to_dict()
    second = _run(list(reversed(shops)), BANK, buildings).to_dict()
    assert first == second
    assert bay_seed("1,2", 5, 0, 1) == bay_seed("1,2", 5, 0, 1) != bay_seed("1,2", 5, 0, 2)
    assert len({b["seed"] for b in first["bays"]}) == len(first["bays"])


def test_a_house_between_two_shops_stays_a_house():
    buildings = _buildings(
        ("a", 0.0, 15.0, 8.0), ("h", 20.0, 15.0, 8.0, "house"), ("c", 40.0, 15.0, 8.0)
    )
    shops = [_node(1, 0.0, 15.0, {"amenity": "cafe"}), _node(2, 40.0, 15.0, {"amenity": "bar"})]
    res = _run(shops, BANK, buildings)
    assert {b.face.building for b in res.bays} == {"a", "c"}


def test_mall_shops_deep_inside_take_free_bays_and_never_squeeze_the_frontage():
    buildings = _buildings(("mall", 0.0, 60.0, 50.0))  # a 100 m mall, its north face at z = 10
    front = [_node(1, -30.0, 12.0, {"shop": "clothes"}), _node(2, 30.0, 12.0, {"amenity": "cafe"})]
    deep = [_node(10 + n, -40.0 + n, 60.0, {"shop": "shoes"}) for n in range(40)]
    res = _run(front + deep, BANK, buildings)
    assert len(res.bays) == 13 and res.narrow_faces == [], "100 m splits into 13 bays of 7.7 m"
    assert res.inside == 40 - 11
    assert all(b.width >= 6.0 for b in res.bays)


def test_apartments_and_detected_houses_take_no_filler():
    buildings = _buildings(
        ("a", 0.0, 15.0, 8.0), ("p", 20.0, 15.0, 8.0, "apartments"), ("c", 40.0, 15.0, 8.0)
    )
    shops = [_node(1, 0.0, 15.0, {"amenity": "cafe"}), _node(2, 40.0, 15.0, {"amenity": "bar"})]
    res = _run(shops, BANK, buildings)
    assert {b.face.building for b in res.bays} == {"a", "c"}
    yes = _buildings(("a", 0.0, 15.0, 8.0), ("y", 20.0, 15.0, 8.0), ("c", 40.0, 15.0, 8.0))
    yes.buildings[1].house = {"type": "terrace"}
    assert {b.face.building for b in _run(shops, BANK, yes).bays} == {"a", "c"}


def test_party_walls_and_side_walls_are_not_frontage():
    # A row of three 8 m wide, 20 m deep buildings touching each other, fronting Bank Street.
    row = SimpleNamespace(
        buildings=[
            SimpleNamespace(
                id=bid,
                osm_id=2000 + n,
                kind="commercial",
                rings=[[(x0, 5.0), (x0 + 8.0, 5.0), (x0 + 8.0, 25.0), (x0, 25.0)]],
            )
            for n, (bid, x0) in enumerate((("r1", 0.0), ("r2", 8.0), ("r3", 16.0)))
        ]
    )
    shops = [_node(n, 4.0 + 8.0 * n, 15.0, {"shop": "clothes"}) for n in range(3)]
    res = _run(shops, BANK, row)
    assert len(res.bays) == 3
    for b in res.bays:
        assert b.face.a[1] == b.face.b[1] == 5.0, "only the walls facing Bank Street"


def test_a_shop_does_not_front_a_gap_too_narrow_for_a_door():
    # The shop's nearest street is Bank Street, but a house stands 2 m off that wall.
    ring = [(0.0, 9.0), (10.0, 9.0), (10.0, 19.0), (0.0, 19.0)]
    shop = SimpleNamespace(id="s", osm_id=1, kind="retail", rings=[ring])
    house = SimpleNamespace(
        id="h", osm_id=2, kind="house", rings=[[(0.0, 4.5), (10.0, 4.5), (10.0, 7.0), (0.0, 7.0)]]
    )
    node = [_node(1, 5.0, 14.0, {"shop": "clothes"})]
    alone = _run(node, BANK, SimpleNamespace(buildings=[shop]))
    assert [b.face.a[1] for b in alone.bays if b.face.a[1] == b.face.b[1]] == [9.0]
    beside = _run(node, BANK, SimpleNamespace(buildings=[shop, house]))
    assert not any(b.face.a[1] == b.face.b[1] == 9.0 and b.face.seg for b in beside.bays)


def test_a_pedestrian_street_is_a_shop_street():
    sparks = SimpleNamespace(
        id="p1",
        kind="pedestrian",
        covered=False,
        name="Sparks Street",
        osm_way_id=7,
        polyline=[(-100.0, 0.0, 0.0), (100.0, 0.0, 0.0)],
    )
    path = SimpleNamespace(
        id="p2",
        kind="footway",
        covered=False,
        name=None,
        osm_way_id=8,
        polyline=[(-100.0, 0.0, 40.0), (100.0, 0.0, 40.0)],
    )
    graph = _graph(pedestrian=[sparks, path])
    res = _run([_node(1, 0.0, 15.0, {"amenity": "cafe"})], graph, _buildings(("a", 0.0, 15.0, 8.0)))
    assert len(res.bays) == 1 and res.bays[0].face.seg.name == "Sparks Street"
    assert res.bays[0].face.a[1] == 7.0, "the face toward Sparks Street, not the footpath"


def test_vacant_shops_do_not_make_a_cluster():
    buildings = _buildings(("a", 0.0, 15.0, 8.0), ("b", 20.0, 15.0, 8.0), ("c", 40.0, 15.0, 8.0))
    shops = [_node(1, 0.0, 15.0, {"shop": "vacant"}), _node(2, 40.0, 15.0, {"shop": "vacant"})]
    res = _run(shops, BANK, buildings)
    assert {b.kind for b in res.bays} == {"vacant"}


def test_a_retail_relation_of_several_ways_is_one_area():
    sq = _square(0.0, 15.0, 30.0) + [_square(0.0, 15.0, 30.0)[0]]
    members = [
        {
            "type": "way",
            "role": "outer",
            "geometry": [{"lat": -z / 1e5, "lon": x / 1e5} for x, z in sq[i : i + 2]],
        }
        for i in range(4)
    ]
    area = {"type": "relation", "id": 9, "tags": {"landuse": "retail"}, "members": members}
    res = _run([area], BANK, _buildings(("m", 0.0, 15.0, 8.0)))
    assert res.bays and {b.kind for b in res.bays} == {"filler"}


def test_a_shop_in_a_courtyard_building_belongs_to_that_building():
    outer = [(-30.0, 5.0), (30.0, 5.0), (30.0, 65.0), (-30.0, 65.0)]
    hole = [(-15.0, 20.0), (15.0, 20.0), (15.0, 50.0), (-15.0, 50.0)]
    ring = SimpleNamespace(id="ring", osm_id=1, kind="commercial", rings=[outer, hole])
    inner = SimpleNamespace(
        id="inner", osm_id=2, kind="commercial", rings=[_square(0.0, 35.0, 5.0)]
    )
    court = _graph(_street("Court Lane", (-10.0, 25.0), (10.0, 25.0), "residential", way=2))
    res = _run(
        [_node(1, 0.0, 35.0, {"amenity": "cafe"})],
        court,
        SimpleNamespace(buildings=[ring, inner]),
    )
    assert [b.face.building for b in res.bays] == ["inner"]


def test_a_shop_between_two_streets_opens_on_the_one_in_its_address():
    # Front Street is nearer, but the shop's address is Back Lane.
    graph = _graph(
        _street("Front Street", (-100.0, 0.0), (100.0, 0.0)),
        _street("Back Lane", (-100.0, 32.0), (100.0, 32.0), "living_street", 2),
    )
    buildings = _buildings(("a", 0.0, 15.0, 8.0))
    for address, street in (("Back Lane", "Back Lane"), (None, "Front Street")):
        tags = {"shop": "books"} | ({"addr:street": address} if address else {})
        res = _run([_node(1, 0.0, 14.0, tags)], graph, buildings)
        assert [b.face.seg.name for b in res.bays if b.kind == "mapped"] == [street]


def test_a_shop_without_an_address_ignores_an_unnamed_road():
    graph = _graph(
        _street("Front Street", (-100.0, 0.0), (100.0, 0.0)),
        _street(None, (-100.0, 32.0), (100.0, 32.0), "living_street", 2),
    )
    res = _run([_node(1, 0.0, 14.0, {"shop": "books"})], graph, _buildings(("a", 0.0, 15.0, 8.0)))
    assert [b.face.seg.name for b in res.bays if b.kind == "mapped"] == ["Front Street"]


def test_every_shop_moved_to_its_address_keeps_a_storefront():
    # More shops than bays, mapped at the Front Street wall and all addressed on Back Lane.
    graph = _graph(
        _street("Front Street", (-100.0, 0.0), (100.0, 0.0)),
        _street("Back Lane", (-100.0, 32.0), (100.0, 32.0), "living_street", 2),
    )
    tags = {"shop": "books", "addr:street": "Back Lane"}
    nodes = [_node(k + 1, -14.0 + 4.0 * k, 1.0, tags) for k in range(8)]
    res = _run(nodes, graph, _buildings(("a", 0.0, 16.0, 15.5)))
    assert [b.face.seg.name for b in res.bays if b.kind == "mapped"] == ["Back Lane"] * 8
