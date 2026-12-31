"""The ground stays under the drawn road surface (fix/ground-through-roads)."""

import numpy as np
import pytest

from osm_import.elevation import SyntheticSource
from osm_import.pack import build_terrain
from osm_import.ribbons import MOST_M, clear_road_surfaces, ground_above, surface_points
from tests.osm_helpers import BBOX
from tests.test_osm_pack import CFG, graph_for

TRACK = {"highway": "raceway", "oneway": "yes", "width": "12"}
# A wide track turning on a slope of about one in seven.
BEND = [(-60, 0), (-20, 0), (0, 10), (10, 30), (10, 90)]
SLOPE = SyntheticSource(slope_x=0.15, hill_height=0.0)


def built(ways, source=SLOPE):
    graph, proj = graph_for(ways, source)
    chunks, _ = build_terrain(graph, source, proj.bbox_local(BBOX), None, 1.5, None, CFG)
    return graph, chunks


def test_ground_through_a_steep_bend_goes_back_under_the_asphalt():
    graph, chunks = built([(1, BEND, TRACK)])
    points = surface_points(graph)
    assert (ground_above(chunks, points) > 0.02).any()  # the fault this fixes
    assert clear_road_surfaces(chunks, graph) > 0
    assert np.nanmax(ground_above(chunks, points)) <= 0.0
    assert clear_road_surfaces(chunks, graph) == 0


def test_a_straight_road_on_flat_ground_is_left_alone():
    graph, chunks = built(
        [(1, [(-60, 0), (60, 0)], TRACK)], SyntheticSource(slope_x=0.0, hill_height=0.0)
    )
    before = [c.heights.copy() for c in chunks]
    assert clear_road_surfaces(chunks, graph) == 0
    assert all((a == c.heights).all() for a, c in zip(before, chunks, strict=True))


def test_ground_only_goes_down_and_chunk_edges_still_meet():
    graph, chunks = built([(1, [(x - 5, z - 20) for x, z in BEND], TRACK)])
    before = {(c.cx, c.cz): c.heights.copy() for c in chunks}
    clear_road_surfaces(chunks, graph)
    after = {(c.cx, c.cz): c.heights for c in chunks}
    for at, h in after.items():
        assert (h <= before[at] + 1e-6).all()
        assert (before[at] - h).max() <= 2 * MOST_M
        if (at[0] + 1, at[1]) in after:
            assert h[:, -1] == pytest.approx(after[(at[0] + 1, at[1])][:, 0])


def test_ground_far_above_a_road_is_not_its_own():
    graph, chunks = built([(1, [(-60, 0), (60, 0)], TRACK)])
    for c in chunks:
        c.heights = c.heights + 3.0  # an abutment's ground
    assert clear_road_surfaces(chunks, graph) == 0


def test_a_road_past_the_edge_of_the_map_has_no_ground_to_measure():
    _, chunks = built([(1, [(-60, 0), (60, 0)], TRACK)])
    far = np.array([[1e5, 0.0, 1e5], [chunks[0].min_x + 10.0, 0.0, chunks[0].min_z + 10.0]])
    assert np.isnan(ground_above(chunks, far)).tolist() == [True, False]
