"""Elevation: sample a DEM for ground height, lift bridges, sink tunnels, limit grades.

Approach:
1. An ElevationSource gives ground height at local (x, z). HrdemSource reads a
   window of NRCan's HRDEM cloud-optimized GeoTIFFs (DEM_SOURCES), reprojects it onto a local
   UTM grid, and caches that grid on disk (gitignored). SyntheticSource is an
   analytic surface for tests. FlatSource is y = 0.
2. The DTM keeps bridge decks as terrain, so vertices of lower roads inside a
   bridge footprint are refilled from their neighbours instead of sampled.
3. Bridge and tunnel edges form chains anchored at the nodes where they meet
   ground-level roads. A chain's deck runs between its anchors' heights and the
   whole chain rises (bridge) or sinks (tunnel) by the largest clearance
   violation against roads crossing it, clearance being
   max(1, |layer|) x bridge_clearance_m. Those vertices are "fixed"; all others
   are "free".
4. Grade limits: a vertex pair along an edge may differ by at most
   max_grade x distance. Fixed vertices propagate lower and upper bounds to free
   vertices (a Dijkstra-like relaxation), free vertices are clamped, and a few
   smoothing passes handle steep natural terrain between free vertices.
5. Touching carriageways share one height (`_share_heights`): where two decks of one layer, or
   two ground motorway carriageways, run with their ribbons touching, each vertex takes the
   higher of their heights (the lower one for ground roads under a deck), and the change
   fades out along every connected road over `blend_m`.
Shared nodes are one vertex, so profiles stay continuous across junctions.
"""

from __future__ import annotations

import hashlib
import heapq
import json
import logging
import math
from dataclasses import dataclass, field
from itertools import pairwise
from pathlib import Path
from typing import Protocol, TypeVar

import numpy as np

from osm_import.config import ImportConfig
from osm_import.graph import PedestrianWay, Point, RoadGraph
from osm_import.osm_data import BBox
from osm_import.projection import Projector

log = logging.getLogger(__name__)
Vertex = TypeVar("Vertex", str, tuple[float, float])
PACK_MM_PER_M = 1000  # export._pt writes coordinates to millimetres

HRDEM_URL = (
    "https://canelevation-dem.s3.ca-central-1.amazonaws.com/"
    "hrdem-mosaic-{res}/{col}_{row}-mosaic-{res}-dtm.tif"
)
HRDEM_CRS = "EPSG:3979"
HRDEM_TILE_M = 500_000.0  # the mosaic is cut into squares of this size, numbered from the west
HRDEM_COL_AT_0, HRDEM_ROW_AT_0 = 6, 3  # the tile whose south-west corner is the CRS origin
HRDEM_LICENSE = "Open Government Licence - Canada"
HRDEM_ATTRIBUTION = "Elevation: High Resolution Digital Elevation Model (HRDEM), Natural Resources Canada, Open Government Licence - Canada"
DEFAULT_GRID_RES_M = 2.0


@dataclass(frozen=True)
class DemSource:
    """One entry of the elevation source table (add-race-tracks)."""

    label: str
    res_m: float
    url: str
    license: str
    attribution: str
    instead: str  # what to try where it has no data


# A source goes in only once its licence is checked to allow redistribution in a pack.
DEM_SOURCES = {
    "hrdem": DemSource(
        "HRDEM 2 m", 2.0, HRDEM_URL, HRDEM_LICENSE, HRDEM_ATTRIBUTION, "--dem hrdem-1m or flat"
    ),
    "hrdem-1m": DemSource(
        "HRDEM 1 m", 1.0, HRDEM_URL, HRDEM_LICENSE, HRDEM_ATTRIBUTION, "--dem hrdem or flat"
    ),
}
DEFAULT_MARGIN_M = 300.0
RAIL_CLEARANCE_M = 6.5  # road deck over the track, room for a train
SMOOTHING_PASSES = 50
SMOOTHING_EPSILON = 0.001


class ElevationSource(Protocol):
    """Ground height at local coordinates."""

    def sample(self, x: float, z: float) -> float: ...

    def describe(self) -> dict: ...


@dataclass
class FlatSource:
    height: float = 0.0

    def sample(self, x: float, z: float) -> float:
        return self.height

    def describe(self) -> dict:
        return {"kind": "flat", "height": self.height}


@dataclass
class SyntheticSource:
    """Gentle slope plus a hill, in metres. Deterministic, for tests and demos."""

    base: float = 60.0
    slope_x: float = 0.01
    hill_height: float = 12.0
    hill_radius: float = 250.0
    hill_x: float = 0.0  # the hill's centre; a region file may move it off the origin
    hill_z: float = 0.0

    def sample(self, x: float, z: float) -> float:
        dx, dz = x - self.hill_x, z - self.hill_z
        r2 = (dx * dx + dz * dz) / (self.hill_radius * self.hill_radius)
        return self.base + self.slope_x * x + self.hill_height * math.exp(-r2)

    def describe(self) -> dict:
        out = {
            "kind": "synthetic",
            "base": self.base,
            "slope_x": self.slope_x,
            "hill_height": self.hill_height,
        }
        if self.hill_x or self.hill_z:
            out["hill_centre"] = [self.hill_x, self.hill_z]
            out["hill_radius"] = self.hill_radius
        return out


@dataclass
class GridSource:
    """Bilinear sampling of a regular local grid. Row 0 is the northern edge (smallest z)."""

    heights: np.ndarray
    min_x: float
    min_z: float
    res: float
    meta: dict = field(default_factory=dict)

    def sample(self, x: float, z: float) -> float:
        rows, cols = self.heights.shape
        fx = (x - self.min_x) / self.res
        fz = (z - self.min_z) / self.res
        fx = min(max(fx, 0.0), cols - 1.001)
        fz = min(max(fz, 0.0), rows - 1.001)
        c0, r0 = int(fx), int(fz)
        tx, tz = fx - c0, fz - r0
        h = self.heights
        top = h[r0, c0] * (1 - tx) + h[r0, c0 + 1] * tx
        bottom = h[r0 + 1, c0] * (1 - tx) + h[r0 + 1, c0 + 1] * tx
        return float(top * (1 - tz) + bottom * tz)

    def describe(self) -> dict:
        d = dict(self.meta)
        d.update(
            {
                "kind": d.get("kind", "grid"),
                "grid_res_m": self.res,
                "grid_shape": list(self.heights.shape),
            }
        )
        return d


def hrdem_tiles(bounds: tuple[float, float, float, float], res_m: float) -> list[str]:
    """The mosaic files covering (left, bottom, right, top) in HRDEM_CRS, west to east."""
    cols = range(int(bounds[0] // HRDEM_TILE_M), int(bounds[2] // HRDEM_TILE_M) + 1)
    rows = range(int(bounds[1] // HRDEM_TILE_M), int(bounds[3] // HRDEM_TILE_M) + 1)
    return [
        HRDEM_URL.format(res=f"{res_m:.0f}m", col=c + HRDEM_COL_AT_0, row=r + HRDEM_ROW_AT_0)
        for c in cols
        for r in rows
    ]


def hrdem_source(
    bbox: BBox,
    proj: Projector,
    cache_dir: Path,
    url: str | None = None,
    res: float | None = None,
    margin: float = DEFAULT_MARGIN_M,
    kind: str = "hrdem",
) -> GridSource:
    """Load (or fetch and cache) the elevation grid of table entry `kind` for bbox in the local
    frame, from the mosaic files that cover it (or from `url` alone)."""
    import rasterio
    from rasterio.transform import from_origin
    from rasterio.warp import Resampling, reproject, transform_bounds

    entry = DEM_SOURCES[kind]
    res = res or entry.res_m
    min_x, min_z, max_x, max_z = proj.bbox_local(bbox)
    min_x, min_z = (
        math.floor((min_x - margin) / res) * res,
        math.floor((min_z - margin) / res) * res,
    )
    max_x, max_z = math.ceil((max_x + margin) / res) * res, math.ceil((max_z + margin) / res) * res
    cols, rows = int((max_x - min_x) / res), int((max_z - min_z) / res)
    # Destination grid in UTM: x east = easting - origin_e; z south = origin_n - northing.
    frame = proj.frame
    corners = [proj.turn(x, z) for x in (min_x, max_x) for z in (min_z, max_z)]
    e_lo, e_hi = min(c[0] for c in corners), max(c[0] for c in corners)
    s_lo, s_hi = min(c[1] for c in corners), max(c[1] for c in corners)
    utm = (
        frame.origin_easting + e_lo,
        frame.origin_northing - s_hi,
        frame.origin_easting + e_hi,
        frame.origin_northing - s_lo,
    )
    if url is not None:
        urls = [url]
    else:
        urls = hrdem_tiles(transform_bounds(frame.crs, HRDEM_CRS, *utm), entry.res_m)
    key = hashlib.sha1(
        f"{','.join(urls)}|{proj.frame.to_dict()}|{min_x},{min_z},{max_x},{max_z},{res}".encode()
    ).hexdigest()[:16]
    cache_dir.mkdir(parents=True, exist_ok=True)
    npy_path, meta_path = cache_dir / f"dem_{key}.npy", cache_dir / f"dem_{key}.meta.json"
    if npy_path.is_file() and meta_path.is_file():
        meta = json.loads(meta_path.read_text(encoding="utf-8"))
        log.info("using cached DEM grid %s", npy_path.name)
        return GridSource(np.load(npy_path), min_x, min_z, res, meta)

    if frame.rotation_deg:
        # A turned grid: column steps go along grid x, row steps along grid z, both turned
        # clockwise from east/south by the rotation (see Projector.turn).
        from rasterio.transform import Affine

        ox, oz = proj.turn(min_x, min_z)
        (cx, cz), (rx, rz) = proj.turn(res, 0.0), proj.turn(0.0, res)
        dst_transform = Affine(
            cx, rx, frame.origin_easting + ox, -cz, -rz, frame.origin_northing - oz
        )
    else:
        dst_transform = from_origin(
            frame.origin_easting + min_x, frame.origin_northing - min_z, res, res
        )
    dst = np.full((rows, cols), np.nan, dtype=np.float32)
    source_desc: dict = {}
    for tile in urls:
        log.info("fetching %s window from %s", entry.label, tile)
        try:
            src = rasterio.open(tile)
        except rasterio.errors.RasterioIOError as exc:
            # No file is kept for a square with no data. Anything else is a failed download,
            # and must not pass for missing coverage.
            if "404" not in str(exc):
                raise
            log.warning("%s has no file %s", entry.label, tile)
            continue
        with src:
            from rasterio.windows import from_bounds

            b = transform_bounds(frame.crs, src.crs, *utm)
            pad = 4 * res
            win = from_bounds(
                b[0] - pad, b[1] - pad, b[2] + pad, b[3] + pad, transform=src.transform
            )
            # Whole cells, and past the file's edge as nodata: a read that rounds or clips the
            # window by itself would not match the transform, and would shift the ground.
            win = win.round_offsets().round_lengths(op="ceil")
            part = np.full_like(dst, np.nan)
            reproject(
                source=src.read(1, window=win, boundless=True, fill_value=src.nodata),
                destination=part,
                src_transform=src.window_transform(win),
                src_crs=src.crs,
                src_nodata=src.nodata,
                dst_transform=dst_transform,
                dst_crs=frame.crs,
                dst_nodata=np.nan,
                resampling=Resampling.bilinear,
            )
            dst = np.where(np.isnan(dst), part, dst)
            source_desc = {
                "url": ",".join(urls),
                "crs": str(src.crs),
                "native_res_m": src.res[0],
                "nodata": src.nodata,
            }
    nan_count = int(np.isnan(dst).sum())
    if nan_count == dst.size:
        raise RuntimeError(
            f"{entry.label} ({kind}) has no data for this region (outside its coverage); "
            f"import with {entry.instead}"
        )
    if nan_count:
        log.warning("DEM grid has %d nodata cells; filling with nearest valid value", nan_count)
        dst = _fill_nan(dst)
    from datetime import UTC, datetime

    meta = {
        "kind": kind,
        "source": source_desc,
        "license": entry.license,
        "attribution": entry.attribution,
        "fetched_at": datetime.now(UTC).isoformat(timespec="seconds"),
        "nodata_filled": nan_count,
        "grid_origin_local": [min_x, min_z],
    }
    np.save(npy_path, dst)
    meta_path.write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
    return GridSource(dst, min_x, min_z, res, meta)


def _fill_nan(arr: np.ndarray) -> np.ndarray:
    """Replace NaNs by the nearest valid value (simple iterative dilation)."""
    out = arr.copy()
    for _ in range(64):
        mask = np.isnan(out)
        if not mask.any():
            break
        shifted = [np.roll(out, s, axis=a) for a in (0, 1) for s in (1, -1)]
        stack = np.stack(shifted)
        with np.errstate(all="ignore"):
            fill = np.nanmean(stack, axis=0)
        out[mask] = fill[mask]
    return np.nan_to_num(out, nan=float(np.nanmean(out)))


@dataclass
class ElevationStats:
    min_y: float = 0.0
    max_y: float = 0.0
    fixed_vertices: int = 0
    free_vertices: int = 0
    bound_conflicts: int = 0
    anchorless_spans: int = 0
    contaminated_vertices: int = 0
    vertices_clamped: int = 0
    max_residual_grade: float = 0.0
    edges_over_grade: list[str] = field(default_factory=list)
    shared_deck_vertices: int = 0
    shared_ground_vertices: int = 0
    max_shared_step: float = 0.0
    shared_step_left: float = 0.0
    share_followers: int = 0  # shared vertices left outside a group, set from their partners
    aligned_vertices: int = (
        0  # vertices inserted so side-by-side carriageways pair vertex to vertex
    )
    aligned_dropped: int = 0  # of those, the ones that didn't pair and were taken out again
    shared_groups: int = 0
    tie_rounds: int = 0  # rounds of the grade pass that kept shared groups tied
    clearance_raised: list[str] = field(default_factory=list)
    clearance_short: list[str] = field(default_factory=list)

    def to_dict(self) -> dict:
        return {
            "min_y": round(self.min_y, 3),
            "max_y": round(self.max_y, 3),
            "fixed_vertices": self.fixed_vertices,
            "free_vertices": self.free_vertices,
            "bound_conflicts": self.bound_conflicts,
            "anchorless_spans": self.anchorless_spans,
            "contaminated_vertices": self.contaminated_vertices,
            "vertices_clamped": self.vertices_clamped,
            "max_residual_grade": round(self.max_residual_grade, 4),
            "edges_over_grade": self.edges_over_grade[:50],
            "shared_deck_vertices": self.shared_deck_vertices,
            "shared_ground_vertices": self.shared_ground_vertices,
            "max_shared_step": round(self.max_shared_step, 3),
            "shared_step_left": round(self.shared_step_left, 3),
            "share_followers": self.share_followers,
            "aligned_vertices": self.aligned_vertices,
            "aligned_dropped": self.aligned_dropped,
            "shared_groups": self.shared_groups,
            "tie_rounds": self.tie_rounds,
            "share_rounds_exhausted": self.tie_rounds >= TIE_ROUNDS,
            "clearance_raised": self.clearance_raised,
            "clearance_short": self.clearance_short,
        }


def _span_sign(edge) -> int:
    """+1 for bridge edges, -1 for tunnel edges, 0 otherwise."""
    if edge.bridge:
        return 1
    if edge.tunnel:
        return -1
    return 0


# Wide enough to cover the gap between the two carriageway decks of a divided highway,
# where the DTM still reads deck height a few metres outside either footprint.
FOOTPRINT_MARGIN_M = 10.0
FILL_ITERATIONS = 40
CELL_M = 50.0


def _seg_dist(px: float, pz: float, ax: float, az: float, bx: float, bz: float) -> float:
    """Distance from point p to segment ab in 2D."""
    dx, dz = bx - ax, bz - az
    l2 = dx * dx + dz * dz
    if l2 == 0.0:
        return math.hypot(px - ax, pz - az)
    t = max(0.0, min(1.0, ((px - ax) * dx + (pz - az) * dz) / l2))
    return math.hypot(px - (ax + t * dx), pz - (az + t * dz))


def _seg_intersect(a, b, c, d) -> tuple[float, float] | None:
    """Parameters (t on ab, u on cd) where segments ab and cd cross, or None."""
    r = (b[0] - a[0], b[1] - a[1])
    q = (d[0] - c[0], d[1] - c[1])
    denom = r[0] * q[1] - r[1] * q[0]
    if abs(denom) < 1e-9:
        return None
    w = (c[0] - a[0], c[1] - a[1])
    t = (w[0] * q[1] - w[1] * q[0]) / denom
    u = (w[0] * r[1] - w[1] * r[0]) / denom
    if 0.0 <= t <= 1.0 and 0.0 <= u <= 1.0:
        return t, u
    return None


class _SegmentIndex:
    """Coarse grid over 2D segments for neighbourhood queries."""

    def __init__(self) -> None:
        self.cells: dict[tuple[int, int], list[tuple]] = {}

    def add(self, a: tuple[float, float], b: tuple[float, float], payload) -> None:
        for cx in range(int(min(a[0], b[0]) // CELL_M), int(max(a[0], b[0]) // CELL_M) + 1):
            for cz in range(int(min(a[1], b[1]) // CELL_M), int(max(a[1], b[1]) // CELL_M) + 1):
                self.cells.setdefault((cx, cz), []).append((a, b, payload))

    def near(self, x: float, z: float, radius: float):
        seen = set()
        for cx in range(int((x - radius) // CELL_M), int((x + radius) // CELL_M) + 1):
            for cz in range(int((z - radius) // CELL_M), int((z + radius) // CELL_M) + 1):
                for item in self.cells.get((cx, cz), []):
                    if id(item) not in seen:
                        seen.add(id(item))
                        yield item


def _bridge_index(
    graph: RoadGraph, vertex_keys: dict[str, list[str]], positions: dict[str, tuple[float, float]]
) -> _SegmentIndex:
    idx = _SegmentIndex()
    for eid, e in graph.edges.items():
        if not e.bridge:
            continue
        keys = vertex_keys[eid]
        for i in range(len(keys) - 1):
            idx.add(positions[keys[i]], positions[keys[i + 1]], (eid, keys[i], keys[i + 1]))
    return idx


def _footprint_contamination(
    graph: RoadGraph,
    idx: _SegmentIndex,
    vertex_keys: dict[str, list[str]],
    positions: dict[str, tuple[float, float]],
) -> set[str]:
    """Vertices of lower-layer edges that lie inside a bridge footprint.

    The DTM keeps bridge decks as terrain, so those samples are the deck, not
    the ground. They are refilled from their neighbours.
    """
    bad: set[str] = set()
    for eid, e in graph.edges.items():
        if e.bridge:
            continue
        for key in vertex_keys[eid]:
            x, z = positions[key]
            for a, b, (beid, _, _) in idx.near(x, z, 40.0):
                be = graph.edges[beid]
                if be.layer <= e.layer:
                    continue
                if _seg_dist(x, z, a[0], a[1], b[0], b[1]) <= be.width_m / 2.0 + FOOTPRINT_MARGIN_M:
                    bad.add(key)
                    break
    return bad


def _fill(
    y: dict[str, float], bad: set[str], adj: dict[str, list[tuple[str, float, float]]]
) -> None:
    """Replace contaminated heights by a smooth interpolation of clean neighbours."""
    if not bad:
        return
    order = sorted(bad)
    # Seed from clean neighbours, expanding outward for vertices with none.
    pending = set(order)
    seeded: dict[str, float] = {}
    while pending:
        progress = False
        for key in sorted(pending):
            vals = [
                y[o] if o not in bad else seeded[o]
                for o, _, _ in adj[key]
                if o not in bad or o in seeded
            ]
            if vals:
                seeded[key] = sum(vals) / len(vals)
                pending.discard(key)
                progress = True
        if not progress:
            for key in pending:  # isolated cluster: keep the DTM value
                seeded[key] = y[key]
            break
    for key, val in seeded.items():
        y[key] = val
    for _ in range(FILL_ITERATIONS):
        for key in order:
            neigh = adj[key]
            if neigh:
                y[key] = sum(y[o] for o, _, _ in neigh) / len(neigh)


def _crossing_need(
    graph: RoadGraph,
    eids: list[str],
    vertex_keys: dict[str, list[str]],
    positions: dict[str, tuple[float, float]],
    heights: dict[str, float],
    y: dict[str, float],
    all_idx: _SegmentIndex,
    clearance: float,
    sg: int,
) -> float:
    """Largest clearance violation against roads crossing under (or over) the chain."""
    need = 0.0
    chain_set = set(eids)
    chain_keys = {k for eid in eids for k in vertex_keys[eid]}
    for eid in eids:
        keys = vertex_keys[eid]
        layer = graph.edges[eid].layer
        for i in range(len(keys) - 1):
            a, b = positions[keys[i]], positions[keys[i + 1]]
            mid = ((a[0] + b[0]) / 2.0, (a[1] + b[1]) / 2.0)
            radius = math.dist(a, b) / 2.0 + CELL_M
            for c, d, (oeid, ka, kb) in all_idx.near(mid[0], mid[1], radius):
                if oeid in chain_set or ka in chain_keys or kb in chain_keys:
                    continue  # the chain's own edges and its approaches, which share a node
                other = graph.edges[oeid]
                if sg > 0 and other.layer >= layer:
                    continue
                if sg < 0 and other.layer <= layer:
                    continue
                hit = _seg_intersect(a, b, c, d)
                if hit is None:
                    continue
                t, u = hit
                deck = heights[keys[i]] + (heights[keys[i + 1]] - heights[keys[i]]) * t
                under = y[ka] + (y[kb] - y[ka]) * u
                need = max(
                    need, (under + clearance - deck) if sg > 0 else (deck - (under - clearance))
                )
    return need


def _rail_need(
    graph: RoadGraph,
    eids: list[str],
    vertex_keys: dict[str, list[str]],
    positions: dict[str, tuple[float, float]],
    heights: dict[str, float],
    source: ElevationSource,
) -> float:
    """Largest clearance violation of a bridge chain over the surface railways it crosses; the
    track is taken to lie on the terrain at the crossing."""
    need = 0.0
    for eid in eids if graph.railways else ():
        keys = vertex_keys[eid]
        for ka, kb in pairwise(keys):
            for line in graph.railways:
                for c, d in pairwise(line):
                    hit = _seg_intersect(positions[ka], positions[kb], c, d)
                    if hit is not None:
                        deck = heights[ka] + (heights[kb] - heights[ka]) * hit[0]
                        (ax, az), (bx, bz) = positions[ka], positions[kb]
                        track = source.sample(ax + (bx - ax) * hit[0], az + (bz - az) * hit[0])
                        need = max(need, track + RAIL_CLEARANCE_M - deck)
    return need


def _all_index(
    graph: RoadGraph, vertex_keys: dict[str, list[str]], positions: dict[str, tuple[float, float]]
) -> _SegmentIndex:
    idx = _SegmentIndex()
    for eid in graph.edges:
        keys = vertex_keys[eid]
        for i in range(len(keys) - 1):
            idx.add(positions[keys[i]], positions[keys[i + 1]], (eid, keys[i], keys[i + 1]))
    return idx


def _span_chains(graph: RoadGraph) -> list[list[str]]:
    """Bridge and tunnel chains: connected span edges of one sign, continuing through junctions
    where ramps join the deck. Each chain is sorted, and chains come in order of their root."""
    inc = graph.incident()
    sign_of = {eid: _span_sign(e) for eid, e in graph.edges.items()}
    span_edges = sorted(eid for eid, sg in sign_of.items() if sg != 0)
    parent: dict[str, str] = {eid: eid for eid in span_edges}

    def find(a: str) -> str:
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a

    for eids in inc.values():
        spans = [x for x in eids if sign_of[x] != 0]
        if len(spans) > 1:  # spans continue through this node, whatever else joins here
            for x in spans[1:]:
                if sign_of[x] == sign_of[spans[0]]:
                    ra, rb = find(spans[0]), find(x)
                    if ra != rb:
                        parent[max(ra, rb)] = min(ra, rb)
    chains: dict[str, list[str]] = {}
    for eid in span_edges:
        chains.setdefault(find(eid), []).append(eid)
    return [sorted(chains[root]) for root in sorted(chains)]


def _chain_clearance(graph: RoadGraph, eids: list[str], cfg: ImportConfig) -> float:
    """Clearance a chain keeps over (or under) what it crosses: one per layer of its highest edge."""
    return max(max(1, abs(graph.edges[x].layer)) for x in eids) * cfg.bridge_clearance_m


def _recheck_clearance(
    graph: RoadGraph,
    cfg: ImportConfig,
    y: dict[str, float],
    vertex_keys: dict[str, list[str]],
    positions: dict[str, tuple[float, float]],
) -> dict[str, float]:
    """Each span chain's clearance shortfall on the current heights, by its first edge.

    Shared heights blend into the roads around them after the spans were placed, so a road
    under a deck can come up into its clearance (or one over a tunnel come down onto it)."""
    all_idx = _all_index(graph, vertex_keys, positions)
    short: dict[str, float] = {}
    for eids in _span_chains(graph):
        sg = _span_sign(graph.edges[eids[0]])
        need = _crossing_need(
            graph,
            eids,
            vertex_keys,
            positions,
            y,
            y,
            all_idx,
            _chain_clearance(graph, eids, cfg),
            sg,
        )
        if need > SMOOTHING_EPSILON:
            short[eids[0]] = need
    return short


def clearance_shortfalls(
    graph: RoadGraph, cfg: ImportConfig, tolerance: float = 0.05
) -> list[dict]:
    """Places where a deck sits closer than its clearance over a road it crosses, on the graph's
    final heights (validation). Roads joining the deck's own chain are its approaches, not
    crossings. Each entry names the deck and road edges, where they cross and how much is missing."""
    vertex_keys: dict[str, list[str]] = {}
    positions: dict[str, tuple[float, float]] = {}
    y: dict[str, float] = {}
    for eid in sorted(graph.edges):
        e = graph.edges[eid]
        keys = []
        for i, p in enumerate(e.polyline):
            if i == 0:
                key = f"n:{e.from_node}"
            elif i == len(e.polyline) - 1:
                key = f"n:{e.to_node}"
            else:
                key = f"e:{eid}:{i}"
            keys.append(key)
            positions[key] = (p[0], p[2])
            y[key] = p[1]
        vertex_keys[eid] = keys
    all_idx = _all_index(graph, vertex_keys, positions)
    out: list[dict] = []
    for eids in _span_chains(graph):
        if _span_sign(graph.edges[eids[0]]) <= 0:
            continue
        clearance = _chain_clearance(graph, eids, cfg)
        chain_set = set(eids)
        chain_keys = {k for eid in eids for k in vertex_keys[eid]}
        for eid in eids:
            keys = vertex_keys[eid]
            layer = graph.edges[eid].layer
            for i in range(len(keys) - 1):
                a, b = positions[keys[i]], positions[keys[i + 1]]
                mid = ((a[0] + b[0]) / 2.0, (a[1] + b[1]) / 2.0)
                for c, d, (oeid, ka, kb) in all_idx.near(
                    mid[0], mid[1], math.dist(a, b) / 2.0 + CELL_M
                ):
                    if oeid in chain_set or ka in chain_keys or kb in chain_keys:
                        continue
                    if graph.edges[oeid].layer >= layer:
                        continue
                    hit = _seg_intersect(a, b, c, d)
                    if hit is None:
                        continue
                    t, u = hit
                    deck = y[keys[i]] + (y[keys[i + 1]] - y[keys[i]]) * t
                    under = y[ka] + (y[kb] - y[ka]) * u
                    missing = clearance - (deck - under)
                    if missing > tolerance:
                        out.append(
                            {
                                "deck": eid,
                                "road": oeid,
                                "x": round(a[0] + (b[0] - a[0]) * t, 1),
                                "z": round(a[1] + (b[1] - a[1]) * t, 1),
                                "clearance_m": round(deck - under, 3),
                                "missing_m": round(missing, 3),
                            }
                        )
    out.sort(key=lambda r: (r["deck"], r["road"], r["x"], r["z"]))
    return out


def _span_heights(
    graph: RoadGraph,
    cfg: ImportConfig,
    ground: dict[str, float],
    y: dict[str, float],
    vertex_keys: dict[str, list[str]],
    lengths: dict[str, list[float]],
    positions: dict[str, tuple[float, float]],
    source: ElevationSource,
) -> tuple[dict[str, float], int]:
    """Fixed heights for bridge and tunnel vertices.

    Bridges are grouped into chains (connected bridge edges of the same sign,
    continuing through junctions where ramps join the deck). Chain end nodes
    that also touch a ground-level edge are anchors at ground height; ramps
    joining mid-deck are not anchors, they climb to the deck like approaches.
    Every chain vertex is the inverse-distance weighted mix of the anchor heights
    (linear along a two-anchor bridge). If clearance over a crossing road is
    violated, the whole chain rises (or, for tunnels, sinks) by the largest
    violation. Chains with no anchor sit at ground plus clearance.
    Returns the fixed heights and the number of anchorless chains.
    """
    inc = graph.incident()
    sign_of = {eid: _span_sign(e) for eid, e in graph.edges.items()}
    all_idx = _all_index(graph, vertex_keys, positions)
    fixed: dict[str, float] = {}
    anchorless = 0
    for eids in _span_chains(graph):
        sg = sign_of[eids[0]]
        clearance = _chain_clearance(graph, eids, cfg)
        adj: dict[str, list[tuple[str, float]]] = {}
        chain_keys: set[str] = set()
        for eid in eids:
            keys, segs = vertex_keys[eid], lengths[eid]
            chain_keys.update(keys)
            for i in range(len(keys) - 1):
                adj.setdefault(keys[i], []).append((keys[i + 1], segs[i]))
                adj.setdefault(keys[i + 1], []).append((keys[i], segs[i]))
        chain_set = set(eids)
        anchors = sorted(
            k
            for k in chain_keys
            if k.startswith("n:")
            and sum(1 for x in inc[k[2:]] if x in chain_set) == 1
            and any(sign_of[x] == 0 for x in inc[k[2:]])
        )
        heights: dict[str, float] = {}
        if not anchors:
            anchorless += 1
            for k in chain_keys:
                heights[k] = ground[k] + sg * clearance
        else:
            weights: dict[str, float] = {k: 0.0 for k in chain_keys}
            weighted: dict[str, float] = {k: 0.0 for k in chain_keys}
            for a in anchors:
                dist = {a: 0.0}
                heap = [(0.0, a)]
                while heap:
                    d, k = heapq.heappop(heap)
                    if d > dist[k]:
                        continue
                    for other, seg in adj.get(k, []):
                        nd = d + seg
                        if nd < dist.get(other, math.inf):
                            dist[other] = nd
                            heapq.heappush(heap, (nd, other))
                for k, d in dist.items():
                    w = 1.0 / max(d, 0.01)
                    weights[k] += w
                    weighted[k] += w * y[a]
            for k in chain_keys:
                heights[k] = (
                    weighted[k] / weights[k] if weights[k] > 0 else ground[k] + sg * clearance
                )
            need = _crossing_need(
                graph, eids, vertex_keys, positions, heights, y, all_idx, clearance, sg
            )
            if sg < 0 and need <= 0:
                need = (
                    clearance  # a tunnel with nothing crossing above still runs below the terrain
                )
            if need > 0:
                for k in chain_keys:
                    heights[k] += sg * need
        if sg > 0:
            need = _rail_need(graph, eids, vertex_keys, positions, heights, source)
            for k in chain_keys if need > 0 else ():
                heights[k] += need
        for k, h in heights.items():
            if k not in fixed or (sg > 0 and h > fixed[k]) or (sg < 0 and h < fixed[k]):
                fixed[k] = h
    return fixed, anchorless


def apply_elevation(graph: RoadGraph, source: ElevationSource, cfg: ImportConfig) -> ElevationStats:
    """Set y on every node and polyline vertex in place. Returns statistics."""
    # Vertex model: node vertices "n:<id>", interior vertices "e:<edge id>:<i>".
    ground: dict[str, float] = {}
    y: dict[str, float] = {}
    adj: dict[str, list[tuple[str, float, float]]] = {}  # v -> [(u, distance, grade)]
    vertex_keys: dict[str, list[str]] = {}
    lengths: dict[str, list[float]] = {}
    positions: dict[str, tuple[float, float]] = {}

    def add_link(a: str, b: str, d: float, g: float) -> None:
        adj.setdefault(a, []).append((b, d, g))
        adj.setdefault(b, []).append((a, d, g))

    # Vertices added in one pass are projected back onto their partners in the next (a vertex
    # inserted for a third carriageway beside the second); three passes cover every case seen.
    stats_aligned = 0
    inserted: dict[str, set[tuple[float, float]]] = {}
    for _ in range(ALIGN_PASSES):
        added = _align_partner_vertices(graph, cfg, inserted)
        stats_aligned += added
        if not added:
            break
    for nid, node in graph.nodes.items():
        key = f"n:{nid}"
        ground[key] = source.sample(node.position[0], node.position[2])
        y[key] = ground[key]
        positions[key] = (node.position[0], node.position[2])
        adj.setdefault(key, [])

    for eid in sorted(graph.edges):
        e = graph.edges[eid]
        grade = cfg.for_class(e.road_class).max_grade
        keys = []
        for i, p in enumerate(e.polyline):
            if i == 0:
                key = f"n:{e.from_node}"
            elif i == len(e.polyline) - 1:
                key = f"n:{e.to_node}"
            else:
                key = f"e:{eid}:{i}"
                ground[key] = source.sample(p[0], p[2])
                y[key] = ground[key]
                positions[key] = (p[0], p[2])
            keys.append(key)
        segs = [
            max(math.dist(e.polyline[i][::2], e.polyline[i + 1][::2]), 0.01)
            for i in range(len(keys) - 1)
        ]
        for i in range(len(keys) - 1):
            add_link(keys[i], keys[i + 1], segs[i], grade)
        vertex_keys[eid] = keys
        lengths[eid] = segs

    bridge_idx = _bridge_index(graph, vertex_keys, positions)
    contaminated = _footprint_contamination(graph, bridge_idx, vertex_keys, positions)
    _fill(y, contaminated, adj)
    for key in contaminated:
        ground[key] = y[key]
    fixed, anchorless = _span_heights(
        graph, cfg, ground, y, vertex_keys, lengths, positions, source
    )
    stats = ElevationStats(
        fixed_vertices=len(fixed),
        free_vertices=len(y) - len(fixed),
        anchorless_spans=anchorless,
        contaminated_vertices=len(contaminated),
        aligned_vertices=stats_aligned,
    )
    for key, val in fixed.items():
        y[key] = val

    lower = _propagate(fixed, adj, sign=-1)
    upper = _propagate(fixed, adj, sign=+1)
    for key in list(y):
        if key in fixed:
            continue
        lo, hi = lower.get(key, -math.inf), upper.get(key, math.inf)
        if lo > hi + SMOOTHING_EPSILON:
            stats.bound_conflicts += 1
            y[key] = (lo + hi) / 2.0
            continue
        clamped = min(max(y[key], lo), hi)
        if clamped != y[key]:
            stats.vertices_clamped += 1
        y[key] = clamped

    _smooth(y, fixed, lower, upper, adj)
    grouped: set[str] = set()
    shared, beside, groups, followers = _share_heights(
        graph, cfg, y, vertex_keys, positions, adj, stats, contaminated, set(fixed)
    )
    if shared:
        # The shared vertices are pinned like the spans; the grade limits run again so the
        # roads blending into them stay within their class's grade.
        pinned = {k: y[k] for k in fixed}
        pinned.update(shared)
        # Shared vertices outside a group are groups of one, except followers, which take their
        # partners' height again after each grade pass (_follow) instead of being lifted alone.
        grouped = {m for g in groups for m in g}
        groups = groups + [[k] for k in sorted(shared) if k not in grouped and k not in followers]
        # Two shared vertices next to each other can disagree (one beside a deck end, the other
        # beside the ground road there); the lower one rises to the grade from the higher, and
        # the rest of its group rises with it so the carriageways stay level with each other.
        stats.tie_rounds += _tie_groups(y, pinned, groups, adj, set(fixed))
        _regrade(y, pinned, adj)
        _follow(y, pinned, followers, set(fixed))
        _regrade(y, pinned, adj)
        # The blend and the regrade can lift a road under a deck into its clearance (the spans
        # were placed before sharing): such a chain rises again, like a crossing in _span_heights.
        short = _recheck_clearance(graph, cfg, y, vertex_keys, positions)
        if short:
            chains = {eids[0]: eids for eids in _span_chains(graph)}
            for first in sorted(short):
                sg = _span_sign(graph.edges[first])
                for k in {k for eid in chains[first] for k in vertex_keys[eid]}:
                    y[k] += sg * short[first]
                    pinned[k] = y[k]
            stats.clearance_raised = sorted(short)
            # A raised chain lifts the carriageways sharing its height too.
            stats.tie_rounds += _tie_groups(y, pinned, groups, adj, set(fixed))
            _regrade(y, pinned, adj)
            _follow(y, pinned, followers, set(fixed))
            _regrade(y, pinned, adj)
            stats.clearance_short = sorted(
                _recheck_clearance(graph, cfg, y, vertex_keys, positions)
            )
            for first in stats.clearance_short:
                log.warning("elevation: span chain %s still short of its clearance", first)
    stats.shared_step_left = _shared_step_left(y, beside)

    # Write back and measure residual grades.
    for nid, node in graph.nodes.items():
        node.position = (node.position[0], y[f"n:{nid}"], node.position[2])
        node.ground_y = ground[f"n:{nid}"]
    worst = 0.0
    for eid in sorted(graph.edges):
        e = graph.edges[eid]
        keys = vertex_keys[eid]
        # A vertex added only to pair with a partner that didn't pair after all goes again: it
        # would only show grade conflicts the longer segment spreads out.
        drop = inserted.get(eid, set())
        pts = [
            (p[0], y[k], p[2])
            for i, (p, k) in enumerate(zip(e.polyline, keys, strict=True))
            if i in (0, len(keys) - 1) or k in grouped or (p[0], p[2]) not in drop
        ]
        stats.aligned_dropped += len(keys) - len(pts)
        e.polyline = pts
        limit = cfg.for_class(e.road_class).max_grade
        edge_worst = 0.0
        for i in range(len(pts) - 1):
            seg = max(math.dist(pts[i][::2], pts[i + 1][::2]), 0.01)
            edge_worst = max(edge_worst, abs(pts[i + 1][1] - pts[i][1]) / seg)
        if edge_worst > limit + 0.005:
            stats.edges_over_grade.append(eid)
        worst = max(worst, edge_worst)
    stats.max_residual_grade = worst
    ys = list(y.values())
    stats.min_y, stats.max_y = (min(ys), max(ys)) if ys else (0.0, 0.0)
    return stats


TIE_ROUNDS = 20
ALIGN_PASSES = 3
SHARED_DEFAULTS = {
    "ground_gap_m": 0.25,
    "ground_classes": ["motorway", "trunk", "motorway_link", "trunk_link", "raceway"],
    "max_step_m": 0.8,
    "blend_m": 30.0,
    "align_min_m": 2.0,
    "align_node_m": 8.0,
    "pair_snap_m": 2.0,
    "group_max_m": 30.0,
    "loose_snap_m": 6.0,
}


def _point_box(p: tuple[float, float]) -> tuple[float, float, float, float]:
    return (p[0], p[1], p[0], p[1])


def _share_setup(graph: RoadGraph, cfg: ImportConfig) -> tuple[dict, float, dict[str, str]]:
    """The sharing rules, the deck gap and which edges are carriageways (deck or ground)."""
    rules = dict(SHARED_DEFAULTS)
    rules.update(cfg.shared_heights)
    # Decks this close are one deck to the parapets (no wall between them), so one height too.
    deck_gap = float(cfg.barriers.get("parapet_shared_deck_gap_m", 3.5))
    ground_classes = set(rules["ground_classes"])
    kinds: dict[str, str] = {}
    for eid, e in graph.edges.items():
        if e.tunnel:
            continue
        if e.bridge:
            kinds[eid] = "deck"
        elif e.road_class in ground_classes:
            kinds[eid] = "ground"
    return rules, deck_gap, kinds


def _pair_gap(e, o, kinds: dict[str, str], rules: dict, deck_gap: float) -> float | None:
    """Largest gap between the ribbons of carriageways `e` and `o` that still pairs them, or
    None when they never pair (decks of different layers)."""
    decks = (kinds[e.id] == "deck") + (kinds[o.id] == "deck")
    if decks == 2 and o.layer != e.layer:
        return None
    return deck_gap if decks else rules["ground_gap_m"]


def _align_partner_vertices(
    graph: RoadGraph, cfg: ImportConfig, inserted: dict[str, set[tuple[float, float]]] | None = None
) -> int:
    """Give side-by-side carriageways vertices at matching stations, before any height is set.

    Sharing compares a vertex with the nearest point of its partner. When that point falls
    between two of the partner's vertices its height is interpolated, and equalising one side
    moves the interpolation the other side sees, so the two creep upwards round after round
    and never settle. Here every vertex of a carriageway is projected onto each partner
    carriageway in plan, and the partner gains a vertex there (on the straight segment, so the
    road's shape doesn't change) unless one already lies within `align_min_m`. Sharing then
    pairs vertex with vertex. The caller repeats it so inserted vertices get partners too.
    Returns how many vertices were inserted; their plan positions go into `inserted` (edge ->
    {(x, z)}) so the ones that end up unpaired can be dropped again.
    """
    rules, deck_gap, kinds = _share_setup(graph, cfg)
    if len(kinds) < 2:
        return 0
    min_m = float(rules["align_min_m"])
    node_m = float(rules["align_node_m"])
    idx = _SegmentIndex()
    widest = 0.0
    for eid in sorted(kinds):
        e = graph.edges[eid]
        widest = max(widest, e.width_m)
        pts = e.polyline
        for i in range(len(pts) - 1):
            idx.add((pts[i][0], pts[i][2]), (pts[i + 1][0], pts[i + 1][2]), (eid, i))
    inserts: dict[str, dict[int, list[float]]] = {}  # edge -> segment -> [t]
    for eid in sorted(kinds):
        e = graph.edges[eid]
        for p in e.polyline:
            x, z = p[0], p[2]
            best: dict[str, tuple[float, int, float]] = {}  # partner -> (d, segment, t)
            for a, b, (oid, i) in idx.near(x, z, e.width_m / 2.0 + widest / 2.0 + deck_gap):
                if oid == eid:
                    continue
                o = graph.edges[oid]
                gap = _pair_gap(e, o, kinds, rules, deck_gap)
                if gap is None:
                    continue
                dx, dz = b[0] - a[0], b[1] - a[1]
                l2 = dx * dx + dz * dz
                if l2 == 0.0:
                    continue
                t = max(0.0, min(1.0, ((x - a[0]) * dx + (z - a[1]) * dz) / l2))
                d = math.hypot(x - a[0] - dx * t, z - a[1] - dz * t)
                if d - e.width_m / 2.0 - o.width_m / 2.0 > gap:
                    continue
                if d < best.get(oid, (math.inf,))[0]:
                    best[oid] = (d, i, t)
            for oid, (_d, i, t) in best.items():
                if kinds[oid] == "deck":
                    # A deck's profile is fitted through its own vertices (anchors, clearance
                    # over what it crosses): an added vertex moves the whole span. Decks pair by
                    # snapping or follow instead.
                    continue
                o = graph.edges[oid]
                seg = math.dist(o.polyline[i][::2], o.polyline[i + 1][::2])
                if t * seg < min_m or (1.0 - t) * seg < min_m:
                    continue  # an existing vertex is close enough
                # Not next to a junction or deck end, where the roads meeting there set heights
                # of their own and a short segment would only turn a grade conflict into a cliff.
                q = (
                    o.polyline[i][0] + (o.polyline[i + 1][0] - o.polyline[i][0]) * t,
                    o.polyline[i][2] + (o.polyline[i + 1][2] - o.polyline[i][2]) * t,
                )
                if (
                    min(math.dist(q, o.polyline[0][::2]), math.dist(q, o.polyline[-1][::2]))
                    < node_m
                ):
                    continue
                inserts.setdefault(oid, {}).setdefault(i, []).append(t)
    added = 0
    for oid in sorted(inserts):
        o = graph.edges[oid]
        old = o.polyline
        new: list = []
        for i in range(len(old) - 1):
            new.append(old[i])
            seg = math.dist(old[i][::2], old[i + 1][::2])
            last = 0.0
            for t in sorted(inserts[oid].get(i, [])):
                if (t - last) * seg < min_m or (1.0 - t) * seg < min_m:
                    continue
                a, b = old[i], old[i + 1]
                q = tuple(a[c] + (b[c] - a[c]) * t for c in range(3))
                new.append(q)
                if inserted is not None:
                    inserted.setdefault(oid, set()).add((q[0], q[2]))
                last = t
                added += 1
        new.append(old[-1])
        o.polyline = new
    return added


def _follow(
    y: dict[str, float],
    pinned: dict[str, float],
    followers: dict[str, tuple[list[tuple[str, str, float]], bool]],
    spans: set[str],
) -> None:
    """Set each follower (a shared vertex outside any group) to its partners' height again, by
    its rule (the lowest, or the highest), after the grade pass may have moved the partners. A
    span vertex only ever rises. Followers read their partners and never move them."""
    for k in sorted(followers):
        partners, rule_min = followers[k]
        heights = [y[ka] + (y[kb] - y[ka]) * t for ka, kb, t in partners]
        h = min(heights) if rule_min else max(heights)
        if k in spans:
            h = max(h, y[k])
        y[k] = pinned[k] = h


def _tie_groups(
    y: dict[str, float],
    pinned: dict[str, float],
    groups: list[list[str]],
    adj: dict[str, list[tuple[str, float, float]]],
    fixed: set[str],
) -> int:
    """Keep each group of shared vertices at one height through the grade fix-up.

    Each group first takes the highest of its members (a member may have been lifted alone, by
    the clearance re-check). Then, where the grade limit from a neighbouring pinned vertex wants
    a member higher, the whole group rises to it, not just that member, so the step between the
    carriageways doesn't open again. Groups holding a span vertex stay put. Both moves only raise, and each raise is to a bound set
    by another pinned vertex, so this settles; `TIE_ROUNDS` guards it. Returns the rounds used.
    """
    if not groups:
        return 0
    for rounds in range(1, TIE_ROUNDS + 1):
        changed = False
        lower = _propagate(pinned, adj, sign=-1)
        for g in groups:
            top = max(y[m] for m in g)
            # A group holding a span vertex is anchored by the span's own profile; grade bounds
            # don't lift it (that would lift the deck, and a conflict between two decks' fixed
            # heights would pass along the network). It only levels to its highest member.
            anchored = any(m in fixed for m in g)
            need = (
                -math.inf
                if anchored
                else max((lower.get(m, -math.inf) for m in g), default=-math.inf)
            )
            target = max(top, need)
            for m in g:
                if y[m] < target - SMOOTHING_EPSILON:
                    y[m] = pinned[m] = target
                    changed = True
        if not changed:
            return rounds
    log.warning("shared heights: groups still moving after %d tie rounds", TIE_ROUNDS)
    return TIE_ROUNDS


def _share_heights(
    graph: RoadGraph,
    cfg: ImportConfig,
    y: dict[str, float],
    vertex_keys: dict[str, list[str]],
    positions: dict[str, tuple[float, float]],
    adj: dict[str, list[tuple[str, float, float]]],
    stats: ElevationStats,
    under_decks: set[str] = frozenset(),
    spans: set[str] = frozenset(),
) -> tuple[
    dict[str, float],
    dict[str, list[tuple[str, str, float]]],
    list[list[str]],
    dict[str, tuple[list[tuple[str, str, float]], bool]],
]:
    """One height for carriageways whose ribbons touch (update-shared-deck-heights).

    Each carriageway gets its height from its own anchors, so two decks of one bridge, or two
    carriageways of a motorway on the ground, can sit a little apart where they touch, and the
    side face of the higher one shows as a step. Carriageways here are bridge decks and ground
    roads of `ground_classes`. A vertex is shared when another carriageway runs within the gap
    of its ribbon and within `max_step_m` of its height; a larger difference is a real level
    change (a ramp climbing away) and is kept. Decks of different layers never pair. Where a
    deck is involved the gap is the parapets' shared-deck gap (decks with no wall between them
    must not show a step either); between ground roads it is `ground_gap_m`. Where a deck is
    involved a shared vertex rises to the highest of them, so no deck drops into the clearance
    over the road below. Ground carriageways beside each other (a motorway and its on-ramp)
    merge down to the lowest instead: raising them lifted the ends of a merge and left the road
    between bowed once the raise faded out. Under a deck (`under_decks`) ground roads take the
    lowest too, so the clearance there never shrinks. The rule belongs to the group, so the
    members of one cross-section never pick opposite rules. No span vertex (`spans`) is ever
    lowered and no tunnel vertex moved. Every other vertex within `blend_m` along the network
    of a shared one takes that change, fading linearly, so approaches and side streets meet
    the new heights without a kink.

    Partners pair vertex with vertex where `_align_partner_vertices` gave them matching
    stations (within `pair_snap_m`), or else with the nearer vertex within `loose_snap_m` (near
    a junction or a deck end, where no vertex is inserted): such vertices join one group
    (union-find) and the group takes one height in one pass. A vertex whose partner point is
    still between two vertices follows it: it takes the partner's height but never moves the
    partner, so nothing feeds back, nothing creeps and there are no rounds to run out.
    Returns the shared vertices with their new heights, who is beside whom
    (vertex -> [(ka, kb, t)] per partner) for measuring what step is left, the groups, which
    the grade pass keeps tied (`_tie_groups`), and the followers (vertex -> (partners, takes
    the lowest)), which `_follow` sets again after each grade pass.
    """
    rules, deck_gap, kinds = _share_setup(graph, cfg)
    if len(kinds) < 2:
        return {}, {}, [], {}
    idx = _SegmentIndex()
    widest = 0.0
    for eid in kinds:
        keys = vertex_keys[eid]
        widest = max(widest, graph.edges[eid].width_m)
        for i in range(len(keys) - 1):
            idx.add(positions[keys[i]], positions[keys[i + 1]], (eid, keys[i], keys[i + 1]))
    edges_at: dict[str, list[str]] = {}
    for eid in sorted(kinds):
        for k in vertex_keys[eid]:
            edges_at.setdefault(k, []).append(eid)

    # Who is beside whom is decided once, on the heights as they come in.
    beside: dict[str, list[tuple[str, str, float]]] = {}  # vertex -> [(ka, kb, t)] per partner
    on_deck: dict[str, bool] = {}
    for k in sorted(edges_at):
        x, z = positions[k]
        own = edges_at[k]
        own_nodes = {
            f"n:{n}" for eid in own for n in (graph.edges[eid].from_node, graph.edges[eid].to_node)
        }
        partners: dict[str, tuple[float, str, str, float]] = {}  # edge -> (d, ka, kb, t), closest
        for eid in own:
            e = graph.edges[eid]
            for a, b, (oid, ka, kb) in idx.near(x, z, e.width_m / 2.0 + widest / 2.0 + deck_gap):
                if oid in own:
                    continue
                o = graph.edges[oid]
                gap = _pair_gap(e, o, kinds, rules, deck_gap)
                if gap is None:
                    continue
                dx, dz = b[0] - a[0], b[1] - a[1]
                l2 = dx * dx + dz * dz
                t = 0.0 if l2 == 0 else max(0.0, min(1.0, ((x - a[0]) * dx + (z - a[1]) * dz) / l2))
                if (t <= 0.0 and ka in own_nodes) or (t >= 1.0 and kb in own_nodes):
                    continue  # nearest at a node of this carriageway: a continuation, not beside it
                d = math.hypot(x - a[0] - dx * t, z - a[1] - dz * t)
                if d - e.width_m / 2.0 - o.width_m / 2.0 > gap:
                    continue
                if abs(y[ka] + (y[kb] - y[ka]) * t - y[k]) > rules["max_step_m"]:
                    continue
                if d < partners.get(oid, (math.inf,))[0]:
                    partners[oid] = (d, ka, kb, t)
        if partners:
            beside[k] = [(ka, kb, t) for _d, ka, kb, t in partners.values()]
            on_deck[k] = any(kinds[eid] == "deck" for eid in own)
    if not beside:
        return {}, {}, [], {}

    # The rule belongs to the pair, not the vertex: a ground vertex takes the lowest when it or
    # any of its partners lies under a deck, so two partners never pick opposite rules and swap
    # the step.
    def low(k: str) -> bool:
        return k in under_decks and not any(kinds[eid] == "deck" for eid in edges_at.get(k, ()))

    # A partner counts as under a deck by the end of its segment nearest this vertex, so the two
    # sides of a pair switch rule at the same place where the deck's footprint ends.
    def partner_on_deck(ps: list[tuple[str, str, float]]) -> bool:
        return any(
            kinds.get(eid) == "deck"
            for ka, kb, _t in ps
            for eid in set(edges_at.get(ka, ())) & set(edges_at.get(kb, ()))
        )

    # Only a deck pulls a carriageway up (it can't go down without losing its clearance).
    # Carriageways on the ground beside each other merge down to the lower one, nearer the
    # terrain: raising them instead lifted the ends of a ramp or merge where they meet and left
    # the road between bowed, once the raise faded out along `blend_m`.
    under = {
        k: not on_deck[k] and (low(k) or any(low(ka if t < 0.5 else kb) for ka, kb, t in ps))
        for k, ps in beside.items()
    }
    take_min = {
        k: under[k] or (not on_deck[k] and not partner_on_deck(ps)) for k, ps in beside.items()
    }
    for k, ps in beside.items():
        heights = [y[k]] + [y[ka] + (y[kb] - y[ka]) * t for ka, kb, t in ps]
        stats.max_shared_step = max(stats.max_shared_step, max(heights) - min(heights))
        if on_deck[k]:
            stats.shared_deck_vertices += 1
        else:
            stats.shared_ground_vertices += 1
    # Partners join groups: one height per cross-section, set in one step, so nothing creeps.
    # A partner point within pair_snap_m of a vertex joins that vertex's group; then a partner
    # still between two vertices (near a junction or a deck end, where no vertex was inserted)
    # snaps to the nearer one within loose_snap_m.
    snap = float(rules["pair_snap_m"])
    loose_snap = float(rules["loose_snap_m"])
    parent: dict[str, str] = {}

    def find(k: str) -> str:
        while parent.get(k, k) != k:
            parent[k] = parent.get(parent[k], parent[k])
            k = parent[k]
        return k

    box: dict[str, tuple[float, float, float, float]] = {}  # group root -> plan extent
    roads: dict[str, set[str]] = {}  # group root -> edges its non-node vertices lie on
    low_y: dict[str, float] = {}  # group root -> lowest and highest height coming in
    high_y: dict[str, float] = {}
    group_max = float(rules["group_max_m"])

    def on_roads(k: str) -> set[str]:
        # A node vertex lies on every edge meeting there; counting those would stop a group
        # crossing a junction or deck end at all, so only a mid-edge vertex claims its road.
        return set() if k.startswith("n:") else set(edges_at.get(k, ()))

    def union(a: str, b: str) -> bool:
        """Joins the groups of `a` and `b` unless that would make a group stretch along a road
        (more than group_max_m across, or one road twice) or span a real level change (more
        than max_step_m between its heights). True when they are (now) one group."""
        ra, rb = find(a), find(b)
        if ra == rb:
            return True
        ba, bb = box.get(ra, _point_box(positions[ra])), box.get(rb, _point_box(positions[rb]))
        merged = (min(ba[0], bb[0]), min(ba[1], bb[1]), max(ba[2], bb[2]), max(ba[3], bb[3]))
        ea, eb = roads.get(ra, on_roads(ra)), roads.get(rb, on_roads(rb))
        lo = min(low_y.get(ra, y[ra]), low_y.get(rb, y[rb]))
        hi = max(high_y.get(ra, y[ra]), high_y.get(rb, y[rb]))
        if (
            math.hypot(merged[2] - merged[0], merged[3] - merged[1]) > group_max
            or ea & eb
            or hi - lo > rules["max_step_m"]
        ):
            return False
        root, child = min(ra, rb), max(ra, rb)
        parent[child] = root
        box[root], roads[root] = merged, ea | eb
        low_y[root], high_y[root] = lo, hi
        return True

    def nearest_end(ka: str, kb: str, t: float, within: float) -> str | None:
        """The partner segment's end nearer the partner point, if it lies within `within`."""
        seg = math.dist(positions[ka], positions[kb])
        end, along = (ka, t * seg) if t <= 0.5 else (kb, (1.0 - t) * seg)
        return end if along <= within else None

    loose: dict[str, list[tuple[str, str, float]]] = {}  # partners left between two vertices
    for within in (snap, loose_snap):
        pending = loose if within == loose_snap else beside
        loose = {}
        for k in sorted(pending):
            for ka, kb, t in pending[k]:
                other = nearest_end(ka, kb, t, within)
                if other is None or not union(k, other):
                    loose.setdefault(k, []).append((ka, kb, t))
    members: dict[str, list[str]] = {}
    for k in sorted(set(beside) | set(parent)):
        members.setdefault(find(k), []).append(k)
    groups = [g for _r, g in sorted(members.items()) if len(g) > 1]
    group_of = {m: i for i, g in enumerate(groups) for m in g}
    stats.shared_groups = len(groups)
    # One rule per group: a group with a span or deck vertex never goes down (the deck keeps its
    # clearance), nor one whose height comes from a deck beside it (a loose deck partner: a deck
    # within max_step_m in height is beside the road, not over it); one beside a deck otherwise
    # takes the lowest only where it runs under one; ground carriageways alone take the lowest
    # (merge down).
    group_min = [
        not any(m in spans or on_deck.get(m, False) for m in g)
        and not any(partner_on_deck(loose.get(m, [])) for m in g)
        and (
            any(under.get(m, low(m)) for m in g)
            or not any(partner_on_deck(beside.get(m, [])) for m in g)
        )
        for g in groups
    ]

    # One pass, no rounds: each group takes one height from its members' heights as they came
    # in (and from the partner points they still compare by interpolation); then a vertex left
    # outside any group follows its partners. A follower reads its partners but never moves
    # them, so there is nothing to iterate and nothing creeps.
    work = dict(y)
    for i, g in enumerate(groups):
        heights = [y[m] for m in g]
        for m in g:
            heights += [y[ka] + (y[kb] - y[ka]) * t for ka, kb, t in loose.get(m, ())]
        h = min(heights) if group_min[i] else max(heights)
        for m in g:
            work[m] = h
    followers: dict[str, tuple[list[tuple[str, str, float]], bool]] = {}
    for k in sorted(loose):
        if k in group_of:
            continue
        heights = [work[ka] + (work[kb] - work[ka]) * t for ka, kb, t in loose[k]]
        rule_min = take_min[k] and k not in spans and not partner_on_deck(loose[k])
        work[k] = min(heights) if rule_min else max(heights + ([y[k]] if k in spans else []))
        followers[k] = (loose[k], rule_min)
    stats.share_followers = len(followers)
    for g in groups:
        for m in g:
            beside.setdefault(m, [])
    delta = {k: work[k] - y[k] for k in beside}
    if not delta:
        return {}, beside, groups, followers

    # Fade each change out along the network: nearest shared vertex wins.
    blend = rules["blend_m"]
    dist: dict[str, float] = {k: 0.0 for k in delta}
    source: dict[str, str] = {k: k for k in delta}
    heap = [(0.0, k) for k in sorted(delta)]
    heapq.heapify(heap)
    while heap:
        d, k = heapq.heappop(heap)
        if d > dist[k]:
            continue
        for other, seg, _g in adj[k]:
            nd = d + seg
            if nd < blend and nd < dist.get(other, math.inf):
                dist[other] = nd
                source[other] = source[k]
                heapq.heappush(heap, (nd, other))
    tunnels = {k for eid, e in graph.edges.items() if e.tunnel for k in vertex_keys[eid]}
    for k, d in dist.items():
        change = delta[k] if k in delta else delta[source[k]] * (1.0 - d / blend)
        if k in tunnels or (k in spans and change < 0.0):
            continue  # never lower a deck into its clearance, nor move a tunnel
        y[k] += change
    return {k: y[k] for k in delta}, beside, groups, followers


def _shared_step_left(
    y: dict[str, float], beside: dict[str, list[tuple[str, str, float]]]
) -> float:
    """The largest step still left between a shared vertex and its partners."""
    worst = 0.0
    for k, ps in beside.items():
        heights = [y[k]] + [y[ka] + (y[kb] - y[ka]) * t for ka, kb, t in ps]
        worst = max(worst, max(heights) - min(heights))
    return worst


def _regrade(
    y: dict[str, float], pinned: dict[str, float], adj: dict[str, list[tuple[str, float, float]]]
) -> None:
    """Clamp every free vertex to the grade bounds of the pinned ones, then smooth."""
    lower = _propagate(pinned, adj, sign=-1)
    upper = _propagate(pinned, adj, sign=+1)
    for key, val in y.items():
        if key not in pinned:
            lo, hi = lower.get(key, -math.inf), upper.get(key, math.inf)
            y[key] = (lo + hi) / 2.0 if lo > hi + SMOOTHING_EPSILON else min(max(val, lo), hi)
    _smooth(y, pinned, lower, upper, adj)


def _propagate(
    fixed: dict[Vertex, float], adj: dict[Vertex, list[tuple[Vertex, float, float]]], sign: int
) -> dict[Vertex, float]:
    """Bounds implied by fixed vertices. sign=-1: lower bound (max of y_f - g*d); +1: upper bound (min of y_f + g*d)."""
    best = dict(fixed)
    heap = [(sign * v, k) for k, v in fixed.items()]
    heapq.heapify(heap)
    while heap:
        prio, key = heapq.heappop(heap)
        val = sign * prio
        if val != best.get(key):
            continue
        for other, d, g in adj[key]:
            cand = val + sign * g * d
            cur = best.get(other)
            if cur is None or (sign < 0 and cand > cur) or (sign > 0 and cand < cur):
                best[other] = cand
                heapq.heappush(heap, (sign * cand, other))
    return best


def _smooth(
    y: dict[str, float],
    fixed: dict[str, float],
    lower: dict[str, float],
    upper: dict[str, float],
    adj: dict[str, list[tuple[str, float, float]]],
) -> None:
    """Relax grade violations between free vertices by moving both ends toward each other."""
    order = sorted(k for k in y if k not in fixed)
    for _ in range(SMOOTHING_PASSES):
        moved = 0.0
        for key in order:
            for other, d, g in adj[key]:
                if other < key and other not in fixed:
                    continue  # each free pair handled once, from the smaller key
                limit = g * d
                diff = y[other] - y[key]
                if abs(diff) <= limit + SMOOTHING_EPSILON:
                    continue
                excess = abs(diff) - limit
                if other in fixed:
                    step = excess if diff > 0 else -excess
                    new = y[key] + step
                else:
                    step = excess / 2.0
                    new = y[key] + (step if diff > 0 else -step)
                    new_other = y[other] - (step if diff > 0 else -step)
                    y[other] = min(
                        max(new_other, lower.get(other, -math.inf)), upper.get(other, math.inf)
                    )
                new = min(max(new, lower.get(key, -math.inf)), upper.get(key, math.inf))
                moved += abs(new - y[key])
                y[key] = new
        if moved < SMOOTHING_EPSILON:
            break


def apply_pedestrian_elevation(
    graph: RoadGraph,
    source: ElevationSource,
    cfg: ImportConfig,
    *,
    finalize_sidewalk_joins: bool = True,
) -> int:
    """Sets y on pedestrian polylines. Sidewalks follow the nearest road plus the curb;
    crossings and any vertex inside a road ribbon sit 2 cm above the road; any other way
    within `sidepath_beside_road_m` of a ribbon edge also follows the road (a sidepath in a
    cutting stays with the road, not the hillside); the rest take `source` (the carved
    terrain at pack build, the DTM otherwise). Repair abrupt climbs where a
    terrain sample at a shared sidewalk node disagrees with the road contact. Pack builds
    defer steps until this runs against the carved terrain.
    Returns the vertex count set."""
    ped = cfg.pedestrian
    curb = float(ped.get("curb_height_m", 0.12))
    follow = float(ped.get("follow_road_within_m", 8.0))
    beside = float(ped.get("sidepath_beside_road_m", 4.0))
    min_widths = ped.get("sidewalk_min_width_by_road_m", {})
    idx = _SegmentIndex()
    for eid, e in graph.edges.items():
        if e.tunnel:
            continue
        for i in range(len(e.polyline) - 1):
            a, b = e.polyline[i], e.polyline[i + 1]
            idx.add((a[0], a[2]), (b[0], b[2]), (eid, i))
    ramp = float(ped.get("curb_ramp_m", 0.4))
    along_cos = math.cos(math.radians(float(ped.get("sidewalk_along_road_deg", 50.0))))
    sidewalk_contacts: dict[tuple[float, float], float] = {}
    terrain_heights: dict[tuple[float, float], float] = {}
    paths: list[PedestrianWay] = []
    count = 0
    for w in graph.pedestrian:
        surface = w.layer == 0 and not w.covered and not w.profile
        path = surface and w.kind not in ("sidewalk", "crossing", "steps")
        if path:
            paths.append(w)
        sidewalk_nodes = {p[::2] for p in w.polyline} if surface and w.kind == "sidewalk" else set()
        if not w.covered:
            w.polyline = _split_at_ribbon_edges(w, graph, idx, ramp)
        pts = []
        nearest_class = None
        poly = w.polyline
        for k, p in enumerate(poly):
            x, z = p[0], p[2]
            # The way's direction here, for telling its own street from one crossing over it.
            pa, pb = poly[max(k - 1, 0)], poly[min(k + 1, len(poly) - 1)]
            wdx, wdz = pb[0] - pa[0], pb[2] - pa[2]
            wl = math.hypot(wdx, wdz)
            # A geometric match cannot move the way to a different level. For
            # sidewalks, prefer the street over a driveway descending to a garage.
            same = [math.inf, None, 0.0, None]
            across = [math.inf, None, 0.0, None]
            driveway = [math.inf, None, 0.0, None]
            for a, b, (eid, i) in () if w.covered else idx.near(x, z, follow + 20.0):
                e = graph.edges[eid]
                if e.layer != w.layer or (e.bridge and w.kind not in ("sidewalk", "crossing")):
                    continue
                d = _seg_dist(x, z, a[0], a[1], b[0], b[1])
                pick = same
                if w.kind == "sidewalk":
                    if e.road_class == "parking":
                        pick = driveway
                    elif wl > 0.0:
                        # Prefer a parallel street to an approach crossing overhead at a wide angle.
                        rl = math.hypot(b[0] - a[0], b[1] - a[1])
                        if rl > 0.0:
                            cos = abs(wdx * (b[0] - a[0]) + wdz * (b[1] - a[1])) / (wl * rl)
                            if cos < along_cos:
                                pick = across
                if d < pick[0] and d <= e.width_m / 2.0 + follow:
                    dx, dz = b[0] - a[0], b[1] - a[1]
                    l2 = dx * dx + dz * dz
                    t = (
                        max(0.0, min(1.0, ((x - a[0]) * dx + (z - a[1]) * dz) / l2))
                        if l2 > 0
                        else 0.0
                    )
                    pick[0] = d
                    pick[1] = e.polyline[i][1] + (e.polyline[i + 1][1] - e.polyline[i][1]) * t
                    pick[2] = e.width_m / 2.0
                    pick[3] = e.road_class
            best_d, best_y, best_hw, cls = (
                same if same[1] is not None else across if across[1] is not None else driveway
            )
            if cls is not None:
                nearest_class = cls
            inside_ribbon = best_y is not None and best_d <= best_hw
            beside_road = best_y is not None and best_d <= best_hw + beside
            if w.kind == "sidewalk" and best_y is not None:
                y = best_y + curb
                if (x, z) in sidewalk_nodes and cls != "parking":
                    sidewalk_contacts[x, z] = min(y, sidewalk_contacts.get((x, z), math.inf))
            elif w.kind == "crossing" and best_y is not None:
                y = best_y + 0.02
            elif inside_ribbon:
                y = best_y + 0.02  # a path across a street: flush with it
            elif beside_road:
                y = best_y + curb  # a sidepath hugging a road follows it, not the hillside
            else:
                y = source.sample(x, z)
                if path:
                    terrain_heights[x, z] = y
            pts.append((x, y, z))
            count += 1
        w.polyline = pts
        if w.kind == "sidewalk" and nearest_class is not None:
            w.width_m = max(w.width_m, float(min_widths.get(nearest_class, 0.0)))
    contacts = _join_paths_to_sidewalks(
        paths,
        terrain_heights,
        sidewalk_contacts,
        float(ped.get("max_surface_grade", 0.25)),
        float(ped.get("sidewalk_join_min_step_m", 1.5)),
        finalize=finalize_sidewalk_joins,
    )
    graph.approach_walk_contacts.update(contacts)
    _grade_building_passages(graph.pedestrian, sidewalk_contacts)
    return count


def _grade_building_passages(
    ways: list[PedestrianWay], sidewalk_contacts: dict[tuple[float, float], float]
) -> None:
    """Grade sunken passages between shared sidewalk portals on the street below the building."""
    for w in ways:
        if not w.building_passage or w.layer >= 0 or w.covered:
            continue
        points = w.polyline
        start = sidewalk_contacts.get(points[0][::2])
        end = sidewalk_contacts.get(points[-1][::2])
        if start is None or end is None:
            continue
        distances = [0.0]
        for a, b in pairwise(points):
            distances.append(distances[-1] + math.dist(a[::2], b[::2]))
        length = distances[-1]
        if length <= 0.0:
            continue
        w.polyline = [
            (x, start + (end - start) * (d / length), z)
            for (x, _, z), d in zip(points, distances, strict=True)
        ]
        w.polyline[-1] = (points[-1][0], end, points[-1][2])
        w.profile = "trench"


def _join_paths_to_sidewalks(
    paths: list[PedestrianWay],
    terrain: dict[tuple[float, float], float],
    sidewalks: dict[tuple[float, float], float],
    max_grade: float,
    min_step: float,
    *,
    finalize: bool = True,
) -> set[Point]:
    """Grade toward shared sidewalk heights and return the contacts that needed priority."""
    contacts = {
        point: y for point, y in sidewalks.items() if terrain.get(point, -math.inf) - y >= min_step
    }
    if not contacts:
        return set()
    lowered = contacts.copy()
    neighbours: dict[tuple[float, float], list[tuple[tuple[float, float], float]]] = {}
    fixed: dict[tuple[float, float], float] = {}
    for w in paths:
        for a, b in pairwise(w.polyline):
            az, bz = a[::2], b[::2]
            rounded_run = math.hypot(
                round(a[0], 3) - round(b[0], 3), round(a[2], 3) - round(b[2], 3)
            )
            # Leave a whole number of millimetres of rise so export rounding stays within grade.
            rise = math.floor(
                max_grade * min(math.dist(az, bz), rounded_run) * PACK_MM_PER_M + 1e-9
            )
            rise /= PACK_MM_PER_M
            for point, other in ((a, b), (b, a)):
                key, next_key = point[::2], other[::2]
                if key in terrain:
                    neighbours.setdefault(key, []).append((next_key, rise))
                else:
                    fixed[key] = point[1]

    queue = [(y, point) for point, y in lowered.items()]
    heapq.heapify(queue)
    while queue:
        y, point = heapq.heappop(queue)
        if y != lowered[point]:
            continue
        # A low neighbour can require more lowering than the sidewalk alone. Apply
        # that upper bound before spreading the grade to the next terrain point.
        for other, rise in neighbours.get(point, ()):
            height = lowered.get(other, terrain[other]) if other in terrain else fixed[other]
            y = min(y, height + rise)
        lowered[point] = y
        for other, rise in neighbours.get(point, ()):
            limit = y + rise
            if other in terrain and limit < lowered.get(other, terrain[other]):
                lowered[other] = limit
                heapq.heappush(queue, (limit, other))

    # The first pass comes from the sidewalk. Now pin the boundary on both sides of the
    # affected strip, including roads. If a vertex cannot meet all bounds by going down,
    # it keeps its original height and becomes part of the boundary for the next pass.
    while lowered:
        lower, upper, adj = {}, {}, {}
        for point in lowered:
            adj[point] = []
            for other, rise in neighbours.get(point, ()):
                if other in lowered:
                    adj[point].append((other, rise, 1.0))
                else:
                    height = fixed[other] if other in fixed else terrain[other]
                    lower[point] = max(lower.get(point, -math.inf), height - rise)
                    upper[point] = min(upper.get(point, math.inf), height + rise)
        lower = _propagate(lower, adj, sign=-1)
        upper = _propagate(upper, adj, sign=+1)
        conflicts = [
            point
            for point in lowered
            if lower.get(point, -math.inf) > min(terrain[point], upper.get(point, math.inf)) + 1e-9
        ]
        if conflicts:
            for point in conflicts:
                del lowered[point]
            continue
        for point, target in lowered.items():
            lowered[point] = min(
                max(target, lower.get(point, -math.inf)), upper.get(point, math.inf)
            )
        break

    # A fixed neighbour can keep the solver from reaching the sidewalk. Keep the
    # solved profile away from the contact and use steps for the remaining rise.
    restored = {
        point: y
        for point, y in contacts.items()
        if finalize and lowered.get(point, terrain[point]) != y
    }
    lowered.update(restored)
    for w in paths:
        w.polyline = [(x, lowered.get((x, z), y), z) for x, y, z in w.polyline]
        if any(
            (a[::2] in restored or b[::2] in restored)
            and abs(b[1] - a[1]) > max_grade * math.dist(a[::2], b[::2]) + 1e-9
            for a, b in pairwise(w.polyline)
        ):
            w.kind = w.road_class = "steps"
            w.profile = "trench"
    return {(x, y, z) for (x, z), y in restored.items()}


def _split_at_ribbon_edges(
    w, graph: RoadGraph, idx, ramp: float
) -> list[tuple[float, float, float]]:
    """Inserts vertices where a pedestrian segment enters or leaves a road ribbon: one just
    inside each edge (so the stretch across the road is flush with it) and one a curb ramp
    outside (so the step up to the curb happens at the road edge, not somewhere along the
    sidewalk). Without these a cycleway whose vertices sit on both sidewalks crossed the
    road as a curb-high step."""
    out: list[tuple[float, float, float]] = []
    pl = w.polyline
    for i in range(len(pl) - 1):
        p, q = pl[i], pl[i + 1]
        out.append(p)
        seg_len = math.dist((p[0], p[2]), (q[0], q[2]))
        if seg_len < 1e-6:
            continue
        mx, mz = (p[0] + q[0]) / 2.0, (p[2] + q[2]) / 2.0
        cuts: list[float] = []
        for a, b, (eid, _k) in idx.near(mx, mz, seg_len / 2.0 + 40.0):
            e = graph.edges[eid]
            if e.layer != w.layer or (e.bridge and w.kind not in ("sidewalk", "crossing")):
                continue
            dx, dz = b[0] - a[0], b[1] - a[1]
            length = math.hypot(dx, dz)
            if length < 1e-6:
                continue
            nx, nz = -dz / length, dx / length
            hw = e.width_m / 2.0
            for side in (1.0, -1.0):
                c = (a[0] + nx * hw * side, a[1] + nz * hw * side)
                d = (b[0] + nx * hw * side, b[1] + nz * hw * side)
                hit = _seg_intersect((p[0], p[2]), (q[0], q[2]), c, d)
                if hit is None:
                    continue
                t = hit[0]
                # Which way along the segment is "into" the road: against this edge's normal.
                toward = ((q[0] - p[0]) * nx + (q[2] - p[2]) * nz) * side < 0.0
                inward = (0.05 / seg_len) * (1.0 if toward else -1.0)
                outward = (ramp / seg_len) * (-1.0 if toward else 1.0)
                for tt in (t + inward, t + outward):
                    if 1e-4 < tt < 1.0 - 1e-4:
                        cuts.append(tt)
        for t in sorted({round(c, 6) for c in cuts}):
            out.append((p[0] + (q[0] - p[0]) * t, p[1], p[2] + (q[2] - p[2]) * t))
    out.append(pl[-1])
    return out


def split_pedestrian_under_bridges(graph: RoadGraph) -> int:
    """Removes the parts of paths, footways and cycleways that lie inside a bridge deck's
    footprint (they pass under it), splitting the way around the gap. Sidewalks and
    crossings are kept: they ride on the deck. Returns the number of ways cut."""
    idx = _SegmentIndex()
    for eid, e in graph.edges.items():
        if not e.bridge:
            continue
        for i in range(len(e.polyline) - 1):
            a, b = e.polyline[i], e.polyline[i + 1]
            idx.add((a[0], a[2]), (b[0], b[2]), (eid, i))
    if not idx.cells:
        return 0
    out: list = []
    cut = 0
    for w in graph.pedestrian:
        if w.kind in ("sidewalk", "crossing") or w.covered:
            out.append(w)  # covered ways are already known to pass under; not drawn
            continue
        keep = []
        for p in w.polyline:
            under = False
            for a, b, (eid, _i) in idx.near(p[0], p[2], 30.0):
                e = graph.edges[eid]
                if _seg_dist(p[0], p[2], a[0], a[1], b[0], b[1]) <= e.width_m / 2.0 + 1.0:
                    under = True
                    break
            keep.append(not under)
        if all(keep):
            out.append(w)
            continue
        cut += 1
        piece: list = []
        n = 0
        for p, k in zip(w.polyline, keep, strict=True):
            if k:
                piece.append(p)
            else:
                if len(piece) >= 2:
                    out.append(
                        PedestrianWay(
                            f"{w.id}.{n}",
                            piece,
                            w.road_class,
                            w.osm_way_id,
                            w.name,
                            w.kind,
                            w.width_m,
                            w.covered,
                            profile=w.profile,
                            layer=w.layer,
                            building_passage=w.building_passage,
                        )
                    )
                    n += 1
                piece = []
        if len(piece) >= 2:
            out.append(
                PedestrianWay(
                    f"{w.id}.{n}",
                    piece,
                    w.road_class,
                    w.osm_way_id,
                    w.name,
                    w.kind,
                    w.width_m,
                    w.covered,
                    profile=w.profile,
                    layer=w.layer,
                    building_passage=w.building_passage,
                )
            )
    graph.pedestrian = out
    log.info("pedestrian ways cut under bridges: %d", cut)
    return cut
