import json
from pathlib import Path

import numpy as np
import pytest

from osm_import.cluster import cluster_junctions
from osm_import.config import load_config
from osm_import.elevation import FlatSource, SyntheticSource, apply_elevation
from osm_import.export import graph_to_dict
from osm_import.filter import filter_ways
from osm_import.graph import build_graph
from osm_import.pack import (
    CHUNK_SIZE_M,
    SAMPLES_PER_CHUNK,
    TERRAIN_RES_M,
    build_terrain,
    carve_bridges,
    flatten_roads,
    sample_chunk,
    write_pack,
)
from osm_import.png import decode_heights, encode_heights, read_rgb8, write_rgb8
from osm_import.projection import Projector
from osm_import.validation import validate
from pack_tools.validate import validate_root
from tests.osm_helpers import BBOX, make_data

CFG = load_config()


def graph_for(ways, source):
    data = make_data(ways)
    fr = filter_ways(data, CFG)
    proj = Projector.for_bbox(BBOX)
    g = build_graph(data, fr.drivable, fr.pedestrian, proj, CFG)
    cluster_junctions(g, CFG)
    apply_elevation(g, source, CFG)
    return g, proj


def test_png_round_trip():
    rgb = (np.arange(4 * 5 * 3, dtype=np.uint32) % 256).astype(np.uint8).reshape(4, 5, 3)
    assert np.array_equal(read_rgb8(write_rgb8(rgb)), rgb)


def test_height_encoding_precision():
    h = np.linspace(40.0, 90.0, 65 * 65, dtype=np.float32).reshape(65, 65)
    back = decode_heights(encode_heights(h, 40.0, 90.0), 40.0, 90.0)
    assert np.abs(back - h).max() < 0.001


def test_png_is_deterministic():
    h = np.random.default_rng(1).random((65, 65)).astype(np.float32)
    a = write_rgb8(encode_heights(h, 0.0, 1.0))
    b = write_rgb8(encode_heights(h, 0.0, 1.0))
    assert a == b


def test_sample_chunk_shape_and_edges():
    src = SyntheticSource()
    chunk = sample_chunk(src, 0, 0)
    assert chunk.heights.shape == (SAMPLES_PER_CHUNK, SAMPLES_PER_CHUNK)
    assert chunk.heights[0, 0] == pytest.approx(src.sample(0, 0))
    assert chunk.heights[-1, -1] == pytest.approx(src.sample(CHUNK_SIZE_M, CHUNK_SIZE_M))
    neighbour = sample_chunk(src, 1, 0)
    assert np.array_equal(chunk.heights[:, -1], neighbour.heights[:, 0])  # shared edge


def test_flatten_puts_terrain_under_road():
    g, _ = graph_for(
        [(1, [(-100, 20), (200, 20)], {"highway": "residential", "width": "12"})], FlatSource(50.0)
    )
    from osm_import.pack import _road_footprints

    ground, _ = _road_footprints(g)
    chunk = sample_chunk(FlatSource(50.0), 0, 0)
    chunk.heights += 5.0  # terrain 5 m above the road
    changed = flatten_roads(chunk, ground)
    assert changed > 0
    row = int(20 / TERRAIN_RES_M)  # z = 20 is on the centreline
    assert chunk.heights[row, 10] == pytest.approx(50.0 - 0.03, abs=1e-3)
    assert chunk.heights[row + 4, 10] == pytest.approx(
        55.0
    )  # 16 m: beyond half width 6 + margin 4 + shoulder 3
    assert chunk.heights[row + 2, 10] == pytest.approx(
        50.0 - 0.03, abs=1e-3
    )  # 8 m: inside the flat margin
    assert 50.0 < chunk.heights[row + 3, 10] < 55.0  # 12 m: in the shoulder blend


def test_carve_removes_bridge_deck_ridge():
    g, _ = graph_for(
        [
            (1, [(-100, 20), (0, 20)], {"highway": "primary"}),
            (
                2,
                [(0, 20), (120, 20)],
                {"highway": "primary", "bridge": "yes", "layer": "1", "width": "10"},
            ),
            (3, [(120, 20), (250, 20)], {"highway": "primary"}),
        ],
        FlatSource(50.0),
    )
    from osm_import.pack import _road_footprints

    _, bridges = _road_footprints(g)
    chunk = sample_chunk(FlatSource(50.0), 0, 0)
    row = int(20 / TERRAIN_RES_M)
    chunk.heights[row - 1 : row + 2, 0:32] = 58.0  # the DTM's deck ridge
    changed = carve_bridges(chunk, bridges)
    assert changed > 0
    assert chunk.heights[row, 15] == pytest.approx(50.0, abs=0.5)


def test_carve_never_leaves_a_hillside_above_a_deck():
    # A deck at 50 m through a 70 m hill: the refill seeds from the hill, so the ground under
    # the deck must be forced below the deck or the road is buried at the abutment.
    g, _ = graph_for(
        [
            (1, [(-100, 20), (0, 20)], {"highway": "primary"}),
            (
                2,
                [(0, 20), (120, 20)],
                {"highway": "primary", "bridge": "yes", "layer": "1", "width": "10"},
            ),
            (3, [(120, 20), (250, 20)], {"highway": "primary"}),
        ],
        FlatSource(50.0),
    )
    from osm_import.pack import BRIDGE_UNDER_DECK_M, _road_footprints

    _, bridges = _road_footprints(g)
    chunk = sample_chunk(FlatSource(50.0), 0, 0)
    chunk.heights[:, :] = 70.0
    carve_bridges(chunk, bridges)
    row = int(20 / TERRAIN_RES_M)
    deck_y = g.edges["w2.0"].polyline[0][1]
    assert chunk.heights[row, 15] <= deck_y - BRIDGE_UNDER_DECK_M + 0.01
    assert chunk.heights[row, 60] == pytest.approx(70.0)  # well off the deck: untouched


def test_write_pack_validates_and_round_trips(tmp_path: Path):
    ways = [
        (1, [(-300, 0), (0, 0), (300, 0)], {"highway": "secondary", "name": "Main"}),
        (2, [(0, -300), (0, 0), (0, 300)], {"highway": "residential", "name": "Cross"}),
    ]
    g, proj = graph_for(ways, SyntheticSource())
    bounds = proj.bbox_local(BBOX)
    report = validate(g, CFG, bounds)
    chunks, stats = build_terrain(g, SyntheticSource(), bounds)
    assert stats["chunks"] == len(chunks) > 0
    gd = graph_to_dict(g, BBOX, proj.frame, [{"kind": "synthetic"}], "test", {"kind": "synthetic"})
    out = tmp_path / "pack"
    paths = write_pack(
        out,
        "code430.test-map",
        "Test Map",
        "0.1.0",
        gd,
        report.to_dict(),
        "# r\n",
        chunks,
        proj.frame,
        BBOX,
        None,
    )
    reports = validate_root(out)
    assert reports and all(r.ok for r in reports), [r.errors for r in reports]
    index = json.loads(paths["terrain"].read_text())
    first = index["chunks"][0]
    rgb = read_rgb8((out / first["file"]).read_bytes())
    heights = decode_heights(rgb, first["min_y"], first["max_y"])
    assert heights.shape == (SAMPLES_PER_CHUNK, SAMPLES_PER_CHUNK)
    assert np.abs(heights - chunks[0].heights).max() < 0.01
    assert json.loads(paths["overrides"].read_text()) == {
        "schema_version": 0,
        "edges": {},
        "nodes": {},
    }


def test_lower_road_owns_terrain_where_roads_cross_without_a_node():
    """An embankment road at 71 m crossing an underpass street at 68 m must not wall off the street."""
    from osm_import.pack import _road_footprints

    data = make_data(
        [
            (1, [(-120, 40), (120, 40)], {"highway": "secondary", "name": "Under", "width": "10"}),
            (2, [(40, -120), (40, 200)], {"highway": "motorway", "name": "Over", "width": "14"}),
        ]
    )
    fr = filter_ways(data, CFG)
    proj = Projector.for_bbox(BBOX)
    g = build_graph(data, fr.drivable, fr.pedestrian, proj, CFG)

    class TwoLevels:
        def sample(self, x, z):
            return 71.0 if abs(x - 40) < 12 else 68.0  # DTM shows the embankment

        def describe(self):
            return {"kind": "two-levels"}

    apply_elevation(g, TwoLevels(), CFG)
    ground, _ = _road_footprints(g)
    chunk = sample_chunk(TwoLevels(), 0, 0)
    flatten_roads(chunk, ground)
    row, col = int(40 / TERRAIN_RES_M), int(40 / TERRAIN_RES_M)  # the crossing cell
    assert chunk.heights[row, col] < 69.0
    assert chunk.heights[row, col - 4] < 69.0  # still on Under, 16 m west, inside Over's shoulder


def test_a_turf_in_the_overrides_becomes_the_packs_turf_file(tmp_path: Path):
    """A hand-placed turf (add-hostile-gang 1.2) rides from overrides.json into turf.v0.json."""
    ways = [
        (1, [(-300, 0), (0, 0), (300, 0)], {"highway": "secondary", "name": "Main"}),
        (2, [(0, -300), (0, 0), (0, 300)], {"highway": "residential", "name": "Cross"}),
    ]
    g, proj = graph_for(ways, SyntheticSource())
    bounds = proj.bbox_local(BBOX)
    report = validate(g, CFG, bounds)
    chunks, _stats = build_terrain(g, SyntheticSource(), bounds)
    gd = graph_to_dict(g, BBOX, proj.frame, [{"kind": "synthetic"}], "test", {"kind": "synthetic"})
    out = tmp_path / "pack"
    out.mkdir()
    turf = {
        "id": "market",
        "name": "the Market crew",
        "faction": "double-cross",
        "ring": [[-50.0, -50.0], [50.0, -50.0], [50.0, 50.0], [-50.0, 50.0]],
    }
    (out / "overrides.json").write_text(
        json.dumps({"schema_version": 0, "edges": {}, "nodes": {}, "turf": [turf]}),
        encoding="utf-8",
    )
    paths = write_pack(
        out,
        "code430.test-map",
        "Test Map",
        "0.1.0",
        gd,
        report.to_dict(),
        "# r\n",
        chunks,
        proj.frame,
        BBOX,
        None,
    )
    assert json.loads(paths["turf"].read_text()) == {"schema_version": 0, "turfs": [turf]}
    reports = validate_root(out)
    assert reports and all(r.ok for r in reports), [r.errors for r in reports]


def test_a_lower_sidewalk_beside_a_road_does_not_pull_the_road_edge_down():
    """A corner where the street climbs away from the junction: the sidewalk 1 m lower than the
    road beside it used to win the cells at the road's edge, leaving a 1 m wheel trap."""
    from osm_import.pack import PEDESTRIAN

    road = (-100.0, 20.0, 200.0, 20.0, 52.0, 52.0, 4.0)  # 8 m wide at 52 m: edge at z = 24
    sidewalk = (-100.0, 26.0, 200.0, 26.0, 51.0, 51.0, 1.0, 4.0, 3.0, PEDESTRIAN)
    chunk = sample_chunk(FlatSource(50.0), 0, 0)
    flatten_roads(chunk, [road, sidewalk])
    edge_row = int(24 / TERRAIN_RES_M)
    assert chunk.heights[edge_row, 10] == pytest.approx(52.0 - 0.03, abs=1e-3)
    assert chunk.heights[int(20 / TERRAIN_RES_M), 10] == pytest.approx(52.0 - 0.03, abs=1e-3)


def test_a_road_under_a_sidewalk_still_owns_the_ground_it_covers():
    """The lower-surface rule still holds where one surface is over another: a road under a
    curb-height sidewalk keeps the ground at the road."""
    from osm_import.pack import PEDESTRIAN

    road = (-100.0, 20.0, 200.0, 20.0, 50.0, 50.0, 4.0)
    sidewalk = (-100.0, 21.0, 200.0, 21.0, 50.12, 50.12, 1.0, 4.0, 3.0, PEDESTRIAN)
    chunk = sample_chunk(FlatSource(49.0), 0, 0)
    flatten_roads(chunk, [road, sidewalk])
    assert chunk.heights[int(20 / TERRAIN_RES_M), 10] == pytest.approx(50.0 - 0.03, abs=1e-3)


def test_paths_the_finished_terrain_buries_a_little_are_lifted_onto_it():
    from types import SimpleNamespace

    from osm_import.pack import LIFT_ABOVE_M, lift_buried_paths

    buried = SimpleNamespace(
        covered=False, profile="", kind="sidewalk", polyline=[(0.0, 51.7, 0.0), (10.0, 52.0, 0.0)]
    )
    deep = SimpleNamespace(
        covered=False, profile="", kind="sidewalk", polyline=[(0.0, 47.0, 0.0)]
    )  # under an embankment: it keeps its height, the ground is cut instead
    tunnel = SimpleNamespace(
        covered=False, profile="tunnel", kind="footway", polyline=[(0.0, 51.8, 0.0)]
    )
    graph = SimpleNamespace(pedestrian=[buried, deep, tunnel], approach_walk_contacts=set())
    assert lift_buried_paths(graph, lambda x, z: 52.0) == 1
    assert buried.polyline[0][1] == pytest.approx(52.0 + LIFT_ABOVE_M)
    assert buried.polyline[1][1] == pytest.approx(52.0)  # level with the ground already
    assert deep.polyline[0][1] == 47.0 and tunnel.polyline[0][1] == 51.8


def test_the_ground_is_cut_along_a_path_buried_deep_but_never_under_a_road():
    from types import SimpleNamespace

    from osm_import.pack import cut_under_deep_paths

    chunk = sample_chunk(FlatSource(55.0), 0, 0)  # an embankment 5 m over the path
    path = SimpleNamespace(
        covered=False,
        profile="",
        kind="sidewalk",
        width_m=2.0,
        polyline=[(10.0, 50.0, 40.0), (240.0, 50.0, 40.0)],
    )
    from osm_import.graph import RoadGraph

    graph = RoadGraph(nodes={}, edges={}, pedestrian=[path])
    from osm_import.pack import ChunkSampler

    changed = cut_under_deep_paths([chunk], graph, ChunkSampler([chunk]).sample)
    assert changed > 0
    row = int(40 / TERRAIN_RES_M)
    assert chunk.heights[row, 10] == pytest.approx(50.0 - 0.03, abs=1e-3)
    assert chunk.heights[row + 3, 10] == pytest.approx(55.0)  # 12 m away: untouched


@pytest.mark.parametrize(
    ("building_passage", "underpass_ramp"),
    [(True, False), (False, False), (False, True)],
    ids=["building", "approach", "underpass-ramp"],
)
def test_terrain_cut_clears_a_trench_between_already_clear_portals(
    building_passage, underpass_ramp
):
    from osm_import.graph import PedestrianWay, RoadGraph
    from osm_import.pack import ROAD_SURFACE_DROP_M, ChunkSampler, cut_under_deep_paths

    chunk = sample_chunk(FlatSource(55.0), 0, 0)
    chunk.heights[:, [2, 10]] = 50.0
    passage = PedestrianWay(
        "p1",
        [(8.0, 50.0, 42.0), (40.0, 50.0, 42.0)],
        "footway",
        1,
        None,
        "sidewalk",
        profile="trench",
        layer=-1 if building_passage else 0,
        building_passage=building_passage,
        underpass_ramp=underpass_ramp,
    )
    graph = RoadGraph(nodes={}, edges={}, pedestrian=[passage])
    if not building_passage and not underpass_ramp:
        graph.approach_walk_contacts.add(passage.polyline[-1])
    sampler = ChunkSampler([chunk])
    assert sampler.sample(8.0, 42.0) == sampler.sample(40.0, 42.0) == 50.0
    assert sampler.sample(24.0, 42.0) == 55.0

    assert cut_under_deep_paths([chunk], graph, sampler.sample) > 0
    assert sampler.sample(24.0, 42.0) == pytest.approx(50.0 - ROAD_SURFACE_DROP_M, abs=1e-3)
    assert sampler.sample(24.0, 50.0) == 55.0


def test_an_underpass_ramp_is_cut_only_where_buried_and_only_narrowly():
    """A ramp along a bank: its clear stretch leaves the bank alone, its buried stretch is cut
    within RAMP_CUT_MARGIN_M of its ribbon, not the wide excavation of a building passage, and
    never under a higher walk crossing over it (steps climbing out of it do not count)."""
    from osm_import.graph import PedestrianWay, RoadGraph
    from osm_import.pack import (
        RAMP_CUT_MARGIN_M,
        ROAD_SURFACE_DROP_M,
        ChunkSampler,
        cut_under_deep_paths,
    )

    chunk = sample_chunk(FlatSource(50.0), 0, 0)
    chunk.heights[:, 16:] = 55.0  # a bank from x = 64 m east
    chunk.heights[11:, :] = 55.0  # and along the ramp's south side from z = 44 m
    ramp = PedestrianWay(
        "p1",
        [(8.0, 50.0, 40.0), (56.0, 50.0, 40.0), (100.0, 50.0, 40.0)],
        "footway",
        1,
        None,
        "footway",
        width_m=2.0,
        profile="trench",
        underpass_ramp=True,
    )
    # A walk on the bank crosses over the buried stretch at x = 88 m (the street over a portal).
    over = PedestrianWay(
        "p2", [(88.0, 55.0, 20.0), (88.0, 55.0, 60.0)], "footway", 2, None, "sidewalk", width_m=2.0
    )
    # Steps climb out of the buried stretch at x = 72 m, starting just above the walk.
    steps = PedestrianWay(
        "p3", [(72.0, 50.6, 40.0), (72.0, 52.0, 30.0)], "footway", 3, None, "steps", width_m=2.0
    )
    graph = RoadGraph(nodes={}, edges={}, pedestrian=[ramp, over, steps])
    sampler = ChunkSampler([chunk])
    assert cut_under_deep_paths([chunk], graph, sampler.sample) > 0
    assert sampler.sample(88.0, 40.0) == 55.0  # not undermined
    assert sampler.sample(72.0, 40.0) == pytest.approx(50.0 - ROAD_SURFACE_DROP_M, abs=1e-3)
    # The buried stretch is cut down to the walk.
    assert sampler.sample(80.0, 40.0) == pytest.approx(50.0 - ROAD_SURFACE_DROP_M, abs=1e-3)
    # The clear stretch leaves the bank beside it alone (4 m off the walk).
    assert sampler.sample(32.0, 44.0) == 55.0
    # Beside the buried stretch, beyond the narrow margin, the bank stays.
    assert 1.0 + RAMP_CUT_MARGIN_M < 4.0
    assert sampler.sample(80.0, 44.0) == 55.0


def test_an_underpass_ramp_near_a_streets_level_keeps_clear_of_its_edge():
    """Beside a street, a ramp a little below it is not cut toward the street's edge (a wheel
    trap); one well below it is, in a cutting."""
    from osm_import.graph import PedestrianWay, RoadEdge, RoadGraph, RoadNode
    from osm_import.pack import ROAD_SURFACE_DROP_M, ChunkSampler, cut_under_deep_paths

    chunk = sample_chunk(FlatSource(51.0), 0, 0)
    street = RoadEdge(
        "s", "w", "e", [(0.0, 51.0, 60.0), (240.0, 51.0, 60.0)],
        "residential", 1, 1, False, 40, 7.0, 0, False, False, "s", 1, [],
    )  # fmt: skip
    nodes = {
        "w": RoadNode("w", (0.0, 51.0, 60.0), [1]),
        "e": RoadNode("e", (240.0, 51.0, 60.0), [1]),
    }

    def ramp(rid, x0, x1, y):
        return PedestrianWay(
            rid, [(x0, y, 48.0), (x1, y, 48.0)], "footway", 1, None, "footway",
            width_m=4.0, profile="trench", underpass_ramp=True,
        )  # fmt: skip

    graph = RoadGraph(
        nodes=nodes,
        edges={"s": street},
        pedestrian=[ramp("a", 8, 56, 50.0), ramp("b", 120, 168, 48.0)],
    )
    sampler = ChunkSampler([chunk])
    assert cut_under_deep_paths([chunk], graph, sampler.sample) > 0
    # Both walks are cleared.
    assert sampler.sample(32.0, 48.0) == pytest.approx(50.0 - ROAD_SURFACE_DROP_M, abs=1e-3)
    assert sampler.sample(144.0, 48.0) == pytest.approx(48.0 - ROAD_SURFACE_DROP_M, abs=1e-3)
    # 4 m toward the street: left alone beside the near-level ramp, cut beside the deep one.
    assert sampler.sample(32.0, 52.0) == 51.0
    assert sampler.sample(144.0, 52.0) == pytest.approx(48.0 - ROAD_SURFACE_DROP_M, abs=1e-3)


def _bridge_graph():
    """A level street at 50 m running east along z = 100, and a 7 m deck at 58 m crossing it
    north to south at x = 100 (its approaches are ground roads at 58 m on either side)."""
    from osm_import.graph import RoadEdge, RoadGraph, RoadNode

    def edge(eid, a, b, pts, bridge=False):
        return RoadEdge(
            eid, a, b, pts, "residential", 1, 1, False, 40, 7.0, 0, bridge, False, eid, 1, []
        )

    nodes = {
        "w": RoadNode("w", (0.0, 50.0, 100.0), [1]),
        "e": RoadNode("e", (200.0, 50.0, 100.0), [2]),
        "n0": RoadNode("n0", (100.0, 58.0, 0.0), [3]),
        "n1": RoadNode("n1", (100.0, 58.0, 70.0), [4]),
        "s1": RoadNode("s1", (100.0, 58.0, 130.0), [5]),
        "s0": RoadNode("s0", (100.0, 58.0, 200.0), [6]),
    }
    edges = {
        "street": edge("street", "w", "e", [(0.0, 50.0, 100.0), (200.0, 50.0, 100.0)]),
        "north": edge("north", "n0", "n1", [(100.0, 58.0, 0.0), (100.0, 58.0, 70.0)]),
        "deck": edge("deck", "n1", "s1", [(100.0, 58.0, 70.0), (100.0, 58.0, 130.0)], bridge=True),
        "south": edge("south", "s1", "s0", [(100.0, 58.0, 130.0), (100.0, 58.0, 200.0)]),
    }
    return RoadGraph(nodes, edges, [])


def test_cells_past_a_decks_end_are_not_under_it():
    from osm_import.pack import _road_footprints, _under_decks

    _ground, bridges = _road_footprints(_bridge_graph(), include_pedestrian=False)
    chunk = sample_chunk(FlatSource(50.0), 0, 0)
    under, deck_y = _under_decks(chunk, bridges)
    row, col = int(100 / TERRAIN_RES_M), int(100 / TERRAIN_RES_M)
    assert under[row, col] and deck_y[row, col] == pytest.approx(58.0)
    assert under[row, col + 1]  # 4 m beside the centreline: under the 7 m deck plus its reach
    assert not under[int(60 / TERRAIN_RES_M), col]  # 10 m past the deck's north end
    assert not under[int(140 / TERRAIN_RES_M), col]  # and its south end


def test_the_under_deck_lowering_stops_short_of_where_a_deck_meets_the_ground():
    from types import SimpleNamespace

    from osm_import.pack import _deck_end_fences, _lower_disc

    pts = [(100.0, 58.0, 70.0), (100.0, 58.0, 130.0)]
    ends = [SimpleNamespace(x=100.0, y=58.0, z=70.0), SimpleNamespace(x=100.0, y=58.0, z=130.0)]
    fences = _deck_end_fences(pts, [(e.x, e.y, e.z) for e in ends])
    assert len(fences) == 2
    assert _deck_end_fences(pts, []) == []  # a strip ending in mid-air gets no fence
    chunk = sample_chunk(FlatSource(58.0), 0, 0)
    by_key = {(0, 0): chunk}
    _lower_disc(by_key, 100.0, 70.0, 8.0, 52.0, fences)  # the station at the north end
    col = int(100 / TERRAIN_RES_M)
    assert chunk.heights[int(68 / TERRAIN_RES_M), col] == pytest.approx(58.0)  # behind the end
    assert chunk.heights[int(72 / TERRAIN_RES_M), col] == pytest.approx(58.0)  # one cell inside
    assert chunk.heights[int(76 / TERRAIN_RES_M), col] == pytest.approx(52.0)  # under the deck


def test_a_road_beneath_a_deck_gets_its_bed_back_and_an_approach_does_not_raise_the_ground():
    from osm_import.pack import ROAD_SURFACE_DROP_M, restore_road_beds

    graph = _bridge_graph()
    chunk = sample_chunk(FlatSource(50.0), 0, 0)
    row, col = int(100 / TERRAIN_RES_M), int(100 / TERRAIN_RES_M)
    chunk.heights[row, col] = 48.0  # the under-deck lowering dug under the street
    chunk.heights[int(80 / TERRAIN_RES_M), col] = 50.0  # ground under the deck, past the street
    chunk.heights[int(60 / TERRAIN_RES_M), col] = 52.0  # under the north approach, lowered
    restore_road_beds([chunk], graph)
    assert chunk.heights[row, col] == pytest.approx(50.0 - ROAD_SURFACE_DROP_M, abs=1e-3)
    # Under the deck the approach road's bed (at deck height) is not put back.
    assert chunk.heights[int(80 / TERRAIN_RES_M), col] == pytest.approx(50.0)
    # Past the deck's end the approach owns its bed again.
    assert chunk.heights[int(60 / TERRAIN_RES_M), col] == pytest.approx(
        58.0 - ROAD_SURFACE_DROP_M, abs=1e-3
    )
