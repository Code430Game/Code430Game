"""Hits within MERGE_M of one another and of the same type are one spot; spots are ranked."""

from __future__ import annotations

import json
import math
from collections import Counter
from pathlib import Path

MERGE_M = 5.0
# Worst first: what stops play, then what hurts the car, then what looks wrong.
RANK = [
    "hole",
    "fall",
    "stuck",
    "flip",
    "damage",
    "obstacle",
    "ledge",
    "wheel trap",
    "off road",
    "walk stuck",
    "walk fall",
    "walk step",
    "step",
    "jolt",
    "junction",
    "sidewalk gap",
]


def load_hits(path: Path) -> list[dict]:
    hits = []
    for line in path.read_text().splitlines():
        line = line.strip()
        if line:
            hits.append(json.loads(line))
    return hits


def merge(hits: list[dict], merge_m: float = MERGE_M) -> list[dict]:
    """Greedy single-link clustering per type on a grid: a hit within merge_m of a spot joins it."""
    spots: list[dict] = []
    grid: dict[tuple[str, int, int], list[int]] = {}
    for h in sorted(hits, key=lambda h: -float(h.get("value", 0.0))):
        x, z = float(h["x"]), float(h["z"])
        cx, cz = math.floor(x / merge_m), math.floor(z / merge_m)
        found = None
        for dx in (-1, 0, 1):
            for dz in (-1, 0, 1):
                for si in grid.get((h["type"], cx + dx, cz + dz), []):
                    s = spots[si]
                    if math.hypot(s["x"] - x, s["z"] - z) <= merge_m:
                        found = si
                        break
                if found is not None:
                    break
            if found is not None:
                break
        if found is None:
            spots.append(
                {
                    "type": h["type"],
                    "x": x,
                    "y": float(h.get("y", 0.0)),
                    "z": z,
                    "value": float(h.get("value", 0.0)),
                    "count": 1,
                    "names": Counter({h.get("name", ""): 1}),
                    "lines": Counter({h.get("line", ""): 1}),
                    "struck": Counter({h.get("struck", ""): 1}),
                    "passes": {h.get("pass", "")},
                }
            )
            grid.setdefault((h["type"], cx, cz), []).append(len(spots) - 1)
        else:
            s = spots[found]
            s["count"] += 1
            s["names"][h.get("name", "")] += 1
            s["lines"][h.get("line", "")] += 1
            s["struck"][h.get("struck", "")] += 1
            s["passes"].add(h.get("pass", ""))
    out = []
    for s in spots:
        out.append(
            {
                "type": s["type"],
                "x": round(s["x"], 1),
                "y": round(s["y"], 1),
                "z": round(s["z"], 1),
                "value": round(s["value"], 2),
                "count": s["count"],
                "name": " / ".join(n for n, _ in s["names"].most_common(2) if n),
                "line": s["lines"].most_common(1)[0][0],
                "struck": s["struck"].most_common(1)[0][0],
                "passes": sorted(p for p in s["passes"] if p),
            }
        )
    return rank(out)


def _type_rank(t: str) -> int:
    return RANK.index(t) if t in RANK else len(RANK)


def rank(spots: list[dict]) -> list[dict]:
    """By type (RANK), spots found by more than one pass first, then by value and count."""
    return sorted(
        spots,
        key=lambda s: (_type_rank(s["type"]), -len(s.get("passes", [])), -s["value"], -s["count"]),
    )


def summary_md(pack: str, spots: list[dict], limit: int = 80) -> str:
    by_type = Counter(s["type"] for s in spots)
    lines = [f"# Map survey: {pack}", ""]
    lines.append(
        "Spots by type: "
        + ", ".join(f"{t} {by_type[t]}" for t in sorted(by_type, key=_type_rank))
        + f" ({len(spots)} spots)."
    )
    lines += [
        "",
        "| # | type | where | x, z | value | hits | line | detail |",
        "|---|---|---|---|---|---|---|---|",
    ]
    for i, s in enumerate(spots[:limit], 1):
        lines.append(
            f"| {i} | {s['type']} | {s['name']} | {s['x']:.0f}, {s['z']:.0f} | {s['value']:.2f}"
            f" | {s['count']} | {s['line']} | {s['struck']} |"
        )
    if len(spots) > limit:
        lines.append(f"\n{len(spots) - limit} more in summary.json.")
    return "\n".join(lines) + "\n"


def diff(
    old: list[dict], new: list[dict], merge_m: float = MERGE_M
) -> tuple[list[dict], list[dict]]:
    """(new spots, gone spots): a spot matches one of the same type within merge_m."""

    def matched(s: dict, pool: list[dict]) -> bool:
        return any(
            o["type"] == s["type"] and math.hypot(o["x"] - s["x"], o["z"] - s["z"]) <= merge_m
            for o in pool
        )

    return [s for s in new if not matched(s, old)], [s for s in old if not matched(s, new)]


def diff_md(pack: str, added: list[dict], gone: list[dict], limit: int = 40) -> str:
    lines = [f"# Map survey changes: {pack}", "", f"{len(added)} new, {len(gone)} gone.", ""]
    for title, rows in (("New", added), ("Gone", gone)):
        lines.append(f"## {title}")
        for s in rows[:limit]:
            lines.append(
                f"- {s['type']} · {s['name']} · x {s['x']:.0f}, z {s['z']:.0f} · {s['value']:.2f}"
            )
        if len(rows) > limit:
            lines.append(f"- … {len(rows) - limit} more")
        lines.append("")
    return "\n".join(lines)
