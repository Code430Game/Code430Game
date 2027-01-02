"""Run the import stages end to end."""

from __future__ import annotations

import logging
from dataclasses import dataclass
from pathlib import Path

from osm_import import tags as T
from osm_import.border import BorderResult, clip_graph
from osm_import.circuits import Circuits, Facility, build_circuits
from osm_import.cluster import ClusterStats, cluster_junctions
from osm_import.config import DEFAULT_CONFIG_PATH, ImportConfig, load_config
from osm_import.crossings import infer_bridges
from osm_import.elevation import (
    ElevationSource,
    ElevationStats,
    apply_elevation,
    apply_pedestrian_elevation,
    clearance_shortfalls,
)
from osm_import.export import dump_json, graph_to_dict
from osm_import.filter import FilterResult, filter_ways
from osm_import.forks import shape_forks, shape_splits
from osm_import.gores import build_gores
from osm_import.graph import RoadGraph, build_graph
from osm_import.osm_data import BBox, OsmData
from osm_import.pack import CHUNK_SIZE_M
from osm_import.projection import Projector
from osm_import.shoulders import trim_shoulders
from osm_import.transitions import measure, shape_lane_changes, spread_halves
from osm_import.validation import ValidationReport, render_markdown, validate

log = logging.getLogger(__name__)


@dataclass
class PipelineResult:
    graph: RoadGraph
    report: ValidationReport
    filter_result: FilterResult
    cluster_stats: ClusterStats
    graph_dict: dict
    elevation_stats: ElevationStats | None = None
    circuits: Circuits | None = None  # raceway loops and their laps (circuits.py)
    border: BorderResult | None = None  # the district border's cut and crossings (border.py)


RAIL_KINDS = ("rail", "light_rail", "tram")


def surface_railways(data: OsmData, proj: Projector) -> list[list[tuple[float, float]]]:
    """Railway lines at ground level, as local (x, z) lines a road bridge must clear."""
    out = []
    for wid in sorted(data.ways):
        way = data.ways[wid]
        raised = T.is_truthy(way.tags.get("bridge")) or T.is_truthy(way.tags.get("tunnel"))
        if way.tags.get("railway") not in RAIL_KINDS or raised:
            continue
        nodes = [data.nodes[n] for n in way.nodes if n in data.nodes]
        out.append([proj.to_local(n.lat, n.lon) for n in nodes])
    return [line for line in out if len(line) >= 2]


def run_pipeline(
    data: OsmData,
    bbox: BBox,
    cfg: ImportConfig,
    config_name: str = "road_classes.json",
    elevation: ElevationSource | None = None,
    proj: Projector | None = None,
    border_chunks: tuple[int, int, int, int] | None = None,
    *,
    finalize_sidewalk_joins: bool = True,
    facilities: list[Facility] | None = None,
) -> PipelineResult:
    """Filter, project, build, cluster, elevate, validate. Does not touch disk. `proj`
    defaults to a frame on the bbox centre. With `border_chunks` (a district on the city's
    chunk grid) the graph is cut at the border once its heights are final, so the heights at
    the cut were graded with the road beyond it, as the neighbouring district grades them."""
    fr = filter_ways(data, cfg)
    log.info(
        "filter: %d drivable, %d pedestrian, dropped %s",
        len(fr.drivable),
        len(fr.pedestrian),
        fr.dropped,
    )
    proj = proj or Projector.for_bbox(bbox)
    graph = build_graph(data, fr.drivable, fr.pedestrian, proj, cfg)
    graph.railways = surface_railways(data, proj)
    log.info("graph: %d nodes, %d edges before clustering", len(graph.nodes), len(graph.edges))
    stats = cluster_junctions(graph, cfg)
    log.info(
        "cluster: %d clusters, %d nodes merged, %d edges removed",
        stats.clusters,
        stats.nodes_merged,
        stats.edges_removed,
    )
    fork_stats = shape_forks(graph, cfg)
    split_stats = shape_splits(graph, cfg)
    lane_stats = shape_lane_changes(graph, cfg)
    spread_halves(graph, cfg, lane_stats)
    graph.notes = {
        "filter_dropped": dict(sorted(fr.dropped.items())),
        "junction_clusters": stats.clusters,
        "nodes_merged": stats.nodes_merged,
        "edges_removed_in_clusters": stats.edges_removed,
        "forks": fork_stats.forks,
        "merges": fork_stats.merges,
        "splits": split_stats.splits,
        "lane_changes": lane_stats.cut + lane_stats.narrowed_whole,
        "halves_kept_apart": lane_stats.spread,
    }
    elev_stats: ElevationStats | None = None
    elev_meta: dict | None = None
    crossings = None
    if elevation is not None:
        crossings = infer_bridges(graph, elevation.sample)
        elev_stats = apply_elevation(graph, elevation, cfg)
        trim_shoulders(graph)  # compares heights; before anything reads the final widths
        build_gores(graph, cfg)  # on the final ribbons
        apply_pedestrian_elevation(
            graph, elevation, cfg, finalize_sidewalk_joins=finalize_sidewalk_joins
        )
        elev_meta = dict(sorted(elevation.describe().items()))
        elev_meta["bridge_clearance_m"] = cfg.bridge_clearance_m
        log.info(
            "elevation: y %.1f..%.1f, %d fixed, %d clamped, %d conflicts, %d edges over grade",
            elev_stats.min_y,
            elev_stats.max_y,
            elev_stats.fixed_vertices,
            elev_stats.vertices_clamped,
            elev_stats.bound_conflicts,
            len(elev_stats.edges_over_grade),
        )
    bounds = proj.bbox_local(bbox)
    border = None
    if border_chunks is not None:
        border = clip_graph(graph, border_chunks, CHUNK_SIZE_M)
        bounds = border.rect
        log.info("border: %s", border.counts())
    # After the border: a loop it cuts open is no lap.
    circuits = build_circuits(graph, data, proj, cfg, facilities or [])
    report = validate(graph, cfg, bounds, fr.dropped_by_node())
    if circuits.loops:
        report.summary["circuits"] = [
            {"name": lp.name, "length_m": round(lp.length_m, 1), "edges": len(lp.steps)}
            for lp in circuits.loops
        ]
    report.junction_clusters = stats.to_list()
    report.transitions = measure(graph, cfg)
    if elev_stats is not None:
        report.elevation = elev_stats.to_dict()
        report.elevation["inferred_bridges"] = crossings.to_list() if crossings else []
        # Deck over road on the final heights: every stage that moved a height has run.
        report.elevation["clearance_shortfalls"] = clearance_shortfalls(graph, cfg)
        for sf in report.elevation["clearance_shortfalls"]:
            log.warning(
                "clearance: %s over %s at (%.0f, %.0f) has %.2f m, %.2f m short",
                sf["deck"],
                sf["road"],
                sf["x"],
                sf["z"],
                sf["clearance_m"],
                sf["missing_m"],
            )
    sources = [dict(sorted(data.source.items()))]
    gd = graph_to_dict(graph, bbox, proj.frame, sources, config_name, elev_meta)
    return PipelineResult(graph, report, fr, stats, gd, elev_stats, circuits, border)


def write_outputs(result: PipelineResult, out_dir: Path, title: str) -> dict[str, Path]:
    """Write road_graph.v0.json and the validation report (JSON and Markdown)."""
    out_dir.mkdir(parents=True, exist_ok=True)
    paths = {
        "graph": out_dir / "road_graph.v0.json",
        "report_json": out_dir / "validation_report.json",
        "report_md": out_dir / "validation_report.md",
    }
    dump_json(result.graph_dict, paths["graph"])
    dump_json(result.report.to_dict(), paths["report_json"])
    paths["report_md"].write_text(render_markdown(result.report, title), encoding="utf-8")
    return paths


def load_cfg(path: Path | None) -> tuple[ImportConfig, str]:
    p = path or DEFAULT_CONFIG_PATH
    return load_config(p), p.name
