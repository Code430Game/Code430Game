"""Keeps the ground under the road surface the game draws (fix/ground-through-roads).

Approach: the terrain's flat zones follow the nearest point of a road's centreline, but the game
draws a road as quads between mitred cross-sections, so on a wide road that bends on a slope the
outer edge can lie well under the height its nearest centreline point has, and grass came through
the asphalt. Here the drawn surface is sampled every metre or so, the terrain's triangles are read
at the same points, and wherever the ground is above the asphalt the three grid heights around the
point go down just enough. Lowering one point never raises another, so taking the most any point
asks of each grid height clears them all in one pass.
"""

from __future__ import annotations

import itertools
import math

import numpy as np

from osm_import.graph import RoadGraph
from osm_import.pack import SAMPLES_PER_CHUNK, TERRAIN_RES_M, ChunkTerrain

MITER_LIMIT = 2.0  # RoadGeometry.MITER_LIMIT
SAMPLE_M = 1.0
CLEARANCE_M = 0.01  # under the road's line; the game draws the surface up to 0.02 above it
# Ground further than this above a road is something else's: a deck's abutment, or a road
# crossing higher up.
MOST_M = 0.5


def surface_points(graph: RoadGraph) -> np.ndarray:
    """(x, y, z) samples of every ground-level road's drawn surface, as an (n, 3) array."""
    ends: dict[str, list[tuple[str, tuple[float, float]]]] = {}
    for eid in sorted(graph.edges):
        e = graph.edges[eid]
        if len(e.polyline) >= 2:
            ends.setdefault(e.from_node, []).append((eid, _dir(e.polyline[0], e.polyline[1])))
            ends.setdefault(e.to_node, []).append((eid, _dir(e.polyline[-1], e.polyline[-2])))
    parts = [np.empty((0, 3))]
    for eid in sorted(graph.edges):
        e = graph.edges[eid]
        if e.bridge or e.tunnel or len(e.polyline) < 2:
            continue
        # At a node of two roads the ribbon is mitred with the next one (continuation_dir).
        into = _beyond(ends[e.from_node], eid)
        onward = _beyond(ends[e.to_node], eid)
        left, right = _edges(e.polyline, e.width_m / 2.0, into and (-into[0], -into[1]), onward)
        for i in range(len(left) - 1):
            parts.append(_triangle(right[i], left[i], right[i + 1]))
            parts.append(_triangle(left[i], right[i + 1], left[i + 1]))
    return np.concatenate(parts)


def ground_above(chunks: list[ChunkTerrain], points: np.ndarray) -> np.ndarray:
    """How far the ground stands above each surface point (negative under it, NaN off the map)."""
    grid, x0, z0 = _join(chunks)
    corners, weights, inside = _corners(grid, x0, z0, points)
    above = (grid.ravel()[corners] * weights).sum(axis=1) - points[:, 1]
    return np.where(inside, above, np.nan)


def clear_road_surfaces(chunks: list[ChunkTerrain], graph: RoadGraph) -> int:
    """Lowers the ground wherever it comes through a road's surface. Returns cells changed."""
    points = surface_points(graph)
    if not chunks or not len(points):
        return 0
    grid, x0, z0 = _join(chunks)
    corners, weights, inside = _corners(grid, x0, z0, points)
    height = (grid.ravel()[corners] * weights).sum(axis=1)
    above = height - (points[:, 1] - CLEARANCE_M)
    bad = inside & (above > 0.0) & (above <= MOST_M)
    if not bad.any():
        return 0
    corners, weights, above = corners[bad], weights[bad], above[bad]
    share = weights / (weights**2).sum(axis=1, keepdims=True)  # sums to `above` at the point
    lower = np.zeros(grid.size)
    np.maximum.at(lower, corners.ravel(), (above[:, None] * share).ravel())
    grid -= lower.reshape(grid.shape)
    side = SAMPLES_PER_CHUNK
    for c in chunks:
        r, k = (c.cz - z0) * (side - 1), (c.cx - x0) * (side - 1)
        c.heights = grid[r : r + side, k : k + side].astype(np.float32)
    return int((lower > 0.0).sum())


def _dir(a: tuple, b: tuple) -> tuple[float, float]:
    d = math.hypot(b[0] - a[0], b[2] - a[2]) or 1.0
    return ((b[0] - a[0]) / d, (b[2] - a[2]) / d)


def _beyond(at_node: list, eid: str) -> tuple[float, float] | None:
    """The direction away from a two-road node along the other road."""
    others = [d for other, d in at_node if other != eid]
    return others[0] if len(at_node) == 2 and len(others) == 1 else None


def _edges(
    line: list, half: float, dir_in: tuple | None, dir_out: tuple | None
) -> tuple[list, list]:
    """The ribbon's two edges (RoadGeometry.miter_normals)."""
    dirs = [_dir(a, b) for a, b in itertools.pairwise(line)]
    left, right = [], []
    for i, p in enumerate(line):
        a = dirs[i - 1] if i else (dir_in or dirs[0])
        b = dirs[i] if i < len(dirs) else (dir_out or dirs[-1])
        mx, mz = -a[1] - b[1], a[0] + b[0]
        length = math.hypot(mx, mz)
        if length < 1e-6:
            mx, mz, length = -b[1], b[0], 1.0
        mx, mz = mx / length, mz / length
        k = half / max(mx * -b[1] + mz * b[0], 1.0 / MITER_LIMIT)
        left.append((p[0] + mx * k, p[1], p[2] + mz * k))
        right.append((p[0] - mx * k, p[1], p[2] - mz * k))
    return left, right


def _triangle(a: tuple, b: tuple, c: tuple) -> np.ndarray:
    """Samples of a triangle about SAMPLE_M apart, its corners included."""
    pa, pb, pc = np.array(a), np.array(b), np.array(c)
    longest = max(np.linalg.norm(pb - pa), np.linalg.norm(pc - pa), np.linalg.norm(pc - pb))
    n = max(math.ceil(longest / SAMPLE_M), 1)
    u, v = np.meshgrid(np.arange(n + 1) / n, np.arange(n + 1) / n)
    keep = u + v <= 1.0 + 1e-9
    u, v = u[keep][:, None], v[keep][:, None]
    return pa + (pb - pa) * u + (pc - pa) * v


def _join(chunks: list[ChunkTerrain]) -> tuple[np.ndarray, int, int]:
    """Every chunk's heights as one grid (NaN where there is none), and its first chunk."""
    x0, z0 = min(c.cx for c in chunks), min(c.cz for c in chunks)
    side = SAMPLES_PER_CHUNK
    cols = (max(c.cx for c in chunks) - x0 + 1) * (side - 1) + 1
    rows = (max(c.cz for c in chunks) - z0 + 1) * (side - 1) + 1
    grid = np.full((rows, cols), np.nan)
    for c in chunks:
        r, k = (c.cz - z0) * (side - 1), (c.cx - x0) * (side - 1)
        grid[r : r + side, k : k + side] = c.heights
    return grid, x0, z0


def _corners(
    grid: np.ndarray, x0: int, z0: int, points: np.ndarray
) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """For each point: the flat indices of its terrain triangle's corners, their weights, and
    whether the grid has heights there. A cell is split NE-SW, as the game draws it."""
    rows, cols = grid.shape
    origin = (SAMPLES_PER_CHUNK - 1) * TERRAIN_RES_M
    fx = (points[:, 0] - x0 * origin) / TERRAIN_RES_M
    fz = (points[:, 2] - z0 * origin) / TERRAIN_RES_M
    inside = (fx >= 0) & (fz >= 0) & (fx <= cols - 1) & (fz <= rows - 1)
    c = np.clip(np.floor(fx), 0, cols - 2).astype(int)
    r = np.clip(np.floor(fz), 0, rows - 2).astype(int)
    u, v = fx - c, fz - r
    nw, ne, sw, se = r * cols + c, r * cols + c + 1, (r + 1) * cols + c, (r + 1) * cols + c + 1
    first = u + v <= 1.0
    corners = np.where(first[:, None], np.stack([nw, ne, sw], 1), np.stack([se, sw, ne], 1))
    weights = np.where(
        first[:, None], np.stack([1 - u - v, u, v], 1), np.stack([u + v - 1, 1 - u, 1 - v], 1)
    )
    inside &= np.isfinite(grid.ravel()[corners]).all(axis=1)
    return corners, weights, inside
