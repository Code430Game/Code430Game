"""Yards: front lawns toward the street, backyards behind, paths, frontage, fences."""

import json
import math
from dataclasses import replace
from pathlib import Path

from jsonschema import Draft202012Validator
from shapely import STRtree
from shapely.geometry import LineString, Point, Polygon
from shapely.ops import unary_union

from osm_import import yards
from osm_import.yards import (
    END_BACK_M,
    LOT_REACH_M,
    SIMPLIFY_M,
    _is_square,
    _obstacles,
    build_yards,
)
from tests.test_osm_houses import LANE, STREET, _build, _house, ll

SCHEMA = Path(__file__).parents[2] / "docs" / "pack-format" / "yards.schema.v0.json"


def _yards(houses, ways=STREET):
    result, hints, graph = _build(houses, ways)
    yards = build_yards(result, graph)
    return result, hints, yards, {y.house: y for y in yards.yards}


def _union(polys):
    return unary_union([Polygon(p.exterior) for p in polys])


def test_front_lawn_faces_the_street_and_the_backyard_lies_behind():
    # South of an east-west street (z grows south): front toward smaller z.
    _, hints, _, by = _yards([_house(1, -5, 10, 5, 20, building="detached")])
    y = by["w1.0"]
    front, back = _union(y.front), _union(y.back)
    assert front.area > 20 and back.area > 50
    assert front.centroid.y < 10.5 and back.centroid.y > 19.5
    # Nothing of the yard is on the street or its sidewalk (carriageway half width + 2 m).
    assert front.bounds[1] > 2.0
    # The path leaves the door toward the street, across the lawn.
    assert len(y.path) == 2
    assert Point(y.path[0]).distance(Point(hints["w1.0"].door)) < 0.01
    assert y.path[1][1] < y.path[0][1] - 1.0
    # The frontage runs along the street side of the lawn.
    assert y.frontage and all(max(p[1] for p in line) < 10.0 for line in y.frontage)


def test_neighbours_get_a_fence_between_backyards_not_between_front_lawns():
    houses = [
        _house(1, -12, 10, -2, 20, building="detached"),
        _house(2, 2, 10, 12, 20, building="detached"),
    ]
    _, _, yards, by = _yards(houses)
    assert len(yards.fences) >= 1
    f = yards.fences[0]
    assert set(f.houses) == {"w1.0", "w2.0"}
    line = LineString(f.points)
    assert abs(line.centroid.x) < 1.5  # midway between the two houses
    assert min(p[1] for p in f.points) >= 19.0  # starts at the backs, not in the front lawns
    front = _union(by["w1.0"].front).union(_union(by["w2.0"].front))
    assert line.intersection(front).length < 0.5


def test_a_terrace_row_fences_every_backyard():
    row = [_house(10 + k, k * 6.0, 8, k * 6.0 + 6.0, 18, building="terrace") for k in range(4)]
    _, _, yards, by = _yards(row)
    pairs = {tuple(sorted(f.houses)) for f in yards.fences}
    for k in range(3):
        assert (f"w{10 + k}.0", f"w{11 + k}.0") in pairs
    assert all(by[f"w{10 + k}.0"].path for k in range(4))


def test_no_fence_or_yard_across_a_driveway_or_a_lane():
    drive = [(3, [(0.0, 0.0), (0.0, 40.0)], {"highway": "service", "service": "driveway"})]
    houses = [
        _house(1, -12, 10, -3, 20, building="detached"),
        _house(2, 3, 10, 12, 20, building="detached"),
    ]
    _, _, yards, by = _yards(houses, STREET + drive)
    # (The fixture's projection ends it at 39.5 m, and the fence may start right there.)
    driveway = LineString([(0.0, 0.0), (0.0, 39.5)]).buffer(1.0, cap_style="flat")
    for f in yards.fences:
        assert LineString(f.points).intersection(driveway).length < 0.2
    for y in by.values():
        for p in y.front + y.back + y.side:
            assert p.intersection(driveway).area < 1.0
    # A lane behind: the backyard stops at it.
    _, _, _, by = _yards([_house(1, -5, 30, 5, 40, building="detached")], STREET + LANE)
    assert _union(by["w1.0"].back).bounds[3] < 60.0


def test_yards_export_and_validate():
    houses = [
        _house(1, -12, 10, -2, 20, building="detached"),
        _house(2, 2, 10, 12, 20, building="detached"),
    ]
    _, _, yards, _ = _yards(houses)
    data = yards.to_dict()
    schema = json.loads(SCHEMA.read_text(encoding="utf-8"))
    Draft202012Validator.check_schema(schema)
    assert list(Draft202012Validator(schema).iter_errors(data)) == []
    assert [y["house"] for y in data["yards"]] == ["w1.0", "w2.0"]
    assert _yards(houses)[2].to_dict() == data  # deterministic


def test_a_degenerate_outline_beside_a_house_does_not_break_the_yards():
    # Ottawa had outlines that make_valid turns into lines or collections; mixing those with
    # polygons made GEOS refuse the overlay ("mixed-dimension") and stopped the export.
    from shapely.geometry import GeometryCollection, MultiPolygon
    from shapely.validation import make_valid

    from osm_import.yards import _polygonal

    sliver = make_valid(Polygon([(0, 0), (5, 0), (10, 0), (0, 0)]))  # a flat outline: a line
    bowtie = make_valid(Polygon([(0, 0), (4, 4), (4, 0), (0, 4), (0, 0)]))
    assert _polygonal(sliver).is_empty
    assert isinstance(_polygonal(bowtie), (Polygon, MultiPolygon)) and _polygonal(bowtie).area > 0
    mixed = GeometryCollection([LineString([(0, 0), (1, 1)]), Polygon([(2, 2), (3, 2), (3, 3)])])
    assert _polygonal(mixed).geom_type == "Polygon"
    houses = [
        _house(1, -5, 10, 5, 20, building="detached"),
        {
            "type": "way",
            "id": 2,
            "tags": {"building": "shed"},
            "geometry": [
                {"lat": a, "lon": b} for a, b in [ll(7, 22), ll(9, 22), ll(11, 22), ll(7, 22)]
            ],
        },
        _house(3, 6, 21, 9, 24, building="shed"),
    ]
    _, _, _, by = _yards(houses)
    assert "w1.0" in by


def test_no_yard_in_the_wedge_at_a_bend_between_two_pieces_of_a_street():
    """update-playground: two street pieces with flat ends left an open wedge outside the bend."""
    houses = [_house(1, -5, 10, 5, 20, building="detached")]
    result, _, graph = _build(houses, STREET)
    e = next(iter(graph.edges.values()))
    x, y, z = e.polyline[-1]
    graph.edges["bend"] = replace(
        e, id="bend", from_node=e.to_node, to_node="far", polyline=[(x, y, z), (x + 30, y, z + 60)]
    )
    obstacles, _ = _obstacles(result, {"w1.0"}, graph, None, None)
    half = e.width_m / 2.0
    # On the outside of the bend, just off the corner, inside the carriageway's half width.
    assert unary_union(obstacles).contains(Point(x + half * 0.6, z - half * 0.6))


def test_no_yard_over_a_tunnel():
    """update-playground: the ground over a dug tunnel is cut away; a fence there hung inside it."""
    result, _, graph = _build([_house(1, -5, 10, 5, 20, building="detached")], STREET)
    e = next(iter(graph.edges.values()))
    e.tunnel = True
    obstacles, streets = _obstacles(result, {"w1.0"}, graph, None, None)
    mid = LineString([(p[0], p[2]) for p in e.polyline]).interpolate(0.5, normalized=True)
    assert unary_union(obstacles).contains(mid)
    assert streets == []


# A 120 x 74 m block between four streets, as the suburbs have.
BLOCK = [
    (1, [(-60.0, 0.0), (60.0, 0.0)], {"highway": "residential"}),
    (2, [(-60.0, 74.0), (60.0, 74.0)], {"highway": "residential"}),
    (3, [(-60.0, 0.0), (-60.0, 74.0)], {"highway": "residential"}),
    (4, [(60.0, 0.0), (60.0, 74.0)], {"highway": "residential"}),
]


def _rows(xs, widths):
    """Two rows back to back, facing the long streets."""
    north = [
        _house(10 + k, x, 10, x + w, 21, building="detached")
        for k, (x, w) in enumerate(zip(xs, widths, strict=True))
    ]
    south = [
        _house(30 + k, x, 53, x + w, 64, building="detached")
        for k, (x, w) in enumerate(zip(xs, widths, strict=True))
    ]
    return north + south


def _no_overlaps(by):
    lots = [_union(y.front + y.back + y.side) for y in by.values()]
    for i, a in enumerate(lots):
        for b in lots[i + 1 :]:
            # Outlines are simplified one by one, so two may cross by that much and no more.
            assert a.buffer(-SIMPLIFY_M).intersection(b.buffer(-SIMPLIFY_M)).area < 0.05


def test_two_rows_back_to_back_get_square_yards_and_one_rear_line():
    _, _, yards, by = _yards(_rows([-36, -20, -2, 14], [10, 12, 9, 14]), BLOCK)
    assert yards.by_distance == 0
    assert len(by) == 8 and all(y.back for y in by.values())
    # (The corner lots also take the strip along the side street.)
    for house in ("w11.0", "w12.0", "w31.0", "w32.0"):
        assert all(_is_square(p) for p in by[house].back), house
    # Widths differ; the rear line is the middle of the block for every lot.
    for k in range(4):
        assert abs(_union(by[f"w{10 + k}.0"].back).bounds[3] - 37.0) < 1.5
    _no_overlaps(by)


def test_houses_at_a_blocks_end_have_shallow_yards():
    ends = [
        _house(50, 41, 26, 50, 36, building="detached"),
        _house(51, 41, 39, 50, 49, building="detached"),
    ]
    _, _, _, by = _yards(_rows([-36, -20, -2, 14], [10, 12, 9, 14]) + ends, BLOCK)
    for house in ("w50.0", "w51.0"):
        x0, _, x1, _ = _union(by[house].back).bounds
        assert x1 - x0 <= END_BACK_M + 1.0
    _no_overlaps(by)


def test_a_block_with_houses_on_two_sides_is_all_yards():
    _, _, _, by = _yards(_rows([-36, -20, -2, 14], [10, 12, 9, 14]), BLOCK)
    lots = _union([p for y in by.values() for p in y.front + y.back + y.side])
    # Between the houses, back to back, from the first house to the last.
    middle = Polygon([(-36, 22), (28, 22), (28, 52), (-36, 52)])
    assert middle.difference(lots.buffer(0.3)).area < 1.0


def test_a_lot_stops_at_its_own_street():
    across = _house(60, -5, -21, 5, -10, building="detached")
    _, _, _, by = _yards([_house(61, -5, 10, 5, 21, building="detached"), across], STREET)
    assert all(by[h].front for h in ("w60.0", "w61.0"))
    _no_overlaps(by)


def test_a_house_with_no_street_keeps_the_land_nearest_it():
    far = _house(70, -5, 150, 5, 160, building="detached")
    _, _, yards, _ = _yards([_house(71, -5, 10, 5, 21, building="detached"), far], STREET)
    assert yards.by_distance == 1


def test_a_house_its_neighbours_would_cover_keeps_a_yard():
    # A small house stands at an angle right behind a row: the row's lots run over its land.
    row = [
        _house(80 + k, -20 + k * 12, 10, -10 + k * 12, 20, building="detached") for k in range(3)
    ]
    tilted = _house(90, 0, 0, 1, 1, building="detached")
    ring = [(-4.0, 27.0), (3.0, 24.0), (6.0, 31.0), (-1.0, 34.0), (-4.0, 27.0)]
    tilted["geometry"] = [{"lat": a, "lon": b} for a, b in (ll(x, z) for x, z in ring)]
    _, _, _, by = _yards([*row, tilted], STREET)
    y = by["w90.0"]
    assert sum(p.area for p in y.front + y.back + y.side) > 60
    assert len(by) == 4
    _no_overlaps(by)


def _turned(wid, x, z, angle, w=10.0, d=10.0):
    """A house centred on (x, z), its walls turned by `angle` degrees."""
    c, n = math.cos(math.radians(angle)), math.sin(math.radians(angle))
    corners = [(-w / 2, -d / 2), (w / 2, -d / 2), (w / 2, d / 2), (-w / 2, d / 2), (-w / 2, -d / 2)]
    way = _house(wid, 0, 0, 1, 1, building="detached")
    way["geometry"] = [
        {"lat": a, "lon": b}
        for a, b in (ll(x + u * c - v * n, z + u * n + v * c) for u, v in corners)
    ]
    return way


def test_houses_round_a_bend_share_their_side_lines():
    # A street on a 120 m circle, the houses inside it facing out.
    at = [(math.radians(a), a) for a in range(-40, 41, 10)]
    street = [
        (1, [(120 * math.sin(r), -120 * math.cos(r)) for r, _ in at], {"highway": "residential"})
    ]
    houses = [
        _turned(100 + k, 104 * math.sin(math.radians(a)), -104 * math.cos(math.radians(a)), a)
        for k, a in enumerate((-20, -10, 0, 10, 20))
    ]
    _, _, yards, by = _yards(houses, street)
    assert yards.by_distance == 0
    assert len(by) == 5 and all(y.front and y.back for y in by.values())
    assert len({f.houses for f in yards.fences}) == 4
    _no_overlaps(by)


def test_every_house_on_a_triangular_block_has_a_yard():
    tri = [(-50.0, 0.0), (50.0, 0.0), (0.0, 86.6)]
    street = [(k + 1, [tri[k], tri[(k + 1) % 3]], {"highway": "residential"}) for k in range(3)]
    # One house in the middle of each side, 13 m in, square to its street.
    houses = [_turned(110, 0, 14, 0), _turned(111, 12.9, 36.3, 120), _turned(112, -12.9, 36.3, 240)]
    _, _, _, by = _yards(houses, street)
    assert set(by) == {"w110.0", "w111.0", "w112.0"}
    assert all(sum(p.area for p in y.front + y.back + y.side) > 40 for y in by.values())
    _no_overlaps(by)


def test_uneven_houses_share_one_rear_line():
    # The north row's houses stand 6 to 12 m from the street; the block's middle stays at z 37.
    fronts = [8, 14, 9, 13]
    xs = [-36, -20, -4, 12]
    north = [
        _house(120 + k, x, z, x + 12, z + 11, building="detached")
        for k, (x, z) in enumerate(zip(xs, fronts, strict=True))
    ]
    south = [_house(130 + k, x, 53, x + 12, 64, building="detached") for k, x in enumerate(xs)]
    _, _, _, by = _yards(north + south, BLOCK)
    rear = [_union(by[f"w{120 + k}.0"].back).bounds[3] for k in range(4)]
    # (The corner lots also take what is left beside them.)
    assert abs(rear[1] - rear[2]) < 0.5, rear
    assert all(abs(z - 37.0) < 1.5 for z in rear), rear
    _no_overlaps(by)


def test_a_terrace_is_divided_after_it_got_its_lot_as_a_whole():
    # A terrace whose houses step back and vary in depth, between two detached houses.
    steps = [(8, 19), (9, 18), (8, 21), (9.5, 19)]
    row = [
        _house(140 + k, -12 + 6 * k, z0, -6 + 6 * k, z1, building="terrace")
        for k, (z0, z1) in enumerate(steps)
    ]
    beside = [
        _house(150, -30, 9, -19, 20, building="detached"),
        _house(151, 19, 9, 30, 20, building="detached"),
    ]
    south = [
        _house(160 + k, x, 53, x + 12, 64, building="detached") for k, x in enumerate((-30, -8, 14))
    ]
    _, _, yards, by = _yards(row + beside + south, BLOCK)
    for k in range(4):
        y = by[f"w{140 + k}.0"]
        x0, _, x1, z1 = _union(y.back).bounds
        assert abs((x1 - x0) - 6.0) < 1.0 or k in (0, 3), y.house  # as wide as the house
        assert abs(z1 - 37.0) < 1.5, y.house  # and as deep as the whole row's lot
    pairs = {f.houses for f in yards.fences}
    assert all((f"w{140 + k}.0", f"w{141 + k}.0") in pairs for k in range(3))
    _no_overlaps(by)


def test_no_house_of_a_terrace_loses_its_yard_to_a_house_behind_it():
    # A house standing sideways behind the terrace: its lot covers the land behind three of the
    # six, while the row as a whole still has plenty.
    terrace = [
        _house(170 + k, -18 + 6 * k, 8, -12 + 6 * k, 18, building="terrace") for k in range(6)
    ]
    _, _, _, by = _yards([*terrace, _turned(180, 14, 32, 75)], BLOCK)
    for k in range(6):
        y = by[f"w{170 + k}.0"]
        assert sum(p.area for p in y.front + y.back + y.side) > 30, y.house
    _no_overlaps(by)


def test_a_gap_in_the_row_behind_does_not_step_the_rear_line():
    # Four houses in a row, one house behind the first: all four take its middle-of-block line.
    def box(x, z, n):
        return yards._Box((x, z), (0.0, n), (-n, 0.0), -6.0, 6.0, 11.0, 9.0, 8.0)

    boxes = [box(x, 10.0, -1.0) for x in (0.0, 16.0, 32.0, 48.0)] + [box(0.0, 64.0, 1.0)]
    polys = [Polygon([b.world(*c) for c in ((-6, 0), (6, 0), (6, -11), (-6, -11))]) for b in boxes]
    tree = STRtree(polys)
    rear = yards._rear_lines(boxes, polys, tree, yards._side_lines(boxes, tree))
    assert all(back == rear[0][0] for ends in rear[:4] for back in ends), rear


def test_no_yard_reaches_past_the_limit_or_under_a_house():
    row = [
        _house(190, -12, 8, 0, 20, building="terrace"),
        _house(191, -1, 9, 11, 19, building="terrace"),  # overlaps its neighbour by a metre
    ]
    result, _, _, by = _yards(row, BLOCK)
    polys = {b.id: Polygon(b.rings[0]) for b in result.buildings}
    for house, y in by.items():
        lot = _union(y.front + y.back + y.side)
        far = max(
            Point(c).distance(polys[house]) for p in (*y.back, *y.side) for c in p.exterior.coords
        )
        assert far < LOT_REACH_M + 0.2, (house, far)
        other = next(p for h, p in polys.items() if h != house)
        assert lot.intersection(other.difference(polys[house])).area < 0.5, house


def test_land_across_a_lane_is_free_for_the_house_there():
    # Both houses face the street in the north; a lane runs between them.
    ways = [
        (1, [(-60.0, 0.0), (60.0, 0.0)], {"highway": "residential", "name": "North Street"}),
        (2, [(-60.0, 30.0), (60.0, 30.0)], {"highway": "service"}),
    ]
    houses = [
        _house(200, -5, 10, 5, 20, building="detached"),
        _house(201, -5, 40, 5, 50, building="detached"),
    ]
    _, _, _, by = _yards(houses, ways)
    lawn = _union(by["w201.0"].front)
    assert lawn.contains(Point(0.0, 36.0)), "the land between the lane and its front wall"
    assert by["w201.0"].path
