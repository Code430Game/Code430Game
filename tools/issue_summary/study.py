"""Task 0.3 of update-issue-reports: replay the answer key through the summary step with the
new area list and a confidence, and score it.

    python3 -m issue_summary.study --repo OWNER/NAME [--only 273,274] [--out DIR]

Reads the key from openspec/changes/update-issue-reports/answer-key.md, asks the same free
models the summary step uses (Gemini, then OpenRouter ":free" ids; GEMINI_API_KEY and
OPENROUTER_API_KEY from the environment), posts nothing, and writes study.json (one row per
report) and prints a scorecard: overall accuracy, accuracy before and after reports carried a
play log, per area, and calibration (how often the model is right at each confidence).
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
import time
from pathlib import Path

from . import summary as s

KEY = Path(__file__).resolve().parents[2] / "openspec/changes/update-issue-reports/answer-key.md"

NEW_AREAS = {
    "roads": "road surfaces, junctions, kerbs, sidewalks, paths, parking lots, garages, ramps, "
    "underpasses, retaining walls, falling through the ground",
    "traffic": "other drivers and their cars, buses, traffic rules",
    "vehicles": "driving and handling, the player's car and how cars are built and drawn",
    "pedestrians": "people walking, paramedics on foot",
    "police": "officers, arrests, the wanted level, police sight, the helicopter chasing",
    "combat": "fights, gangs, weapons, shots, damage and fire, pickups",
    "world": "buildings, terrain, water, trees, fences, props",
    "visuals": "how things look: lighting, shadows, effects, beams, signs, textures",
    "performance": "slowdowns, stutter",
    "controls": "buttons, menus, the map and minimap, the HUD, the player character's own "
    "movement and pose",
    "audio": "sound and music",
    "crash": "a crash or freeze",
    "other": "anything else",
}

SCHEMA = json.loads(json.dumps(s.SCHEMA))
SCHEMA["properties"]["suggested_area"]["enum"] = sorted(NEW_AREAS)
SCHEMA["properties"]["confidence"] = {
    "type": "NUMBER",
    "description": "How likely suggested_area is right, from 0 to 1.",
}
SCHEMA["required"] = [*SCHEMA["required"], "confidence"]

_OLD_AREA_BLOCK = re.compile(r"- suggested_area: .*?(?=\n- unclear:)", re.DOTALL)
INSTRUCTIONS = _OLD_AREA_BLOCK.sub(
    lambda _: "- suggested_area: the area that best fits (the player's pick may be wrong):\n"
    + "\n".join(f"  {k} = {v};" for k, v in NEW_AREAS.items())
    + "\n- confidence: how likely your suggested_area is right, from 0 (a guess) to 1 (certain).",
    s.INSTRUCTIONS,
)


def key_rows(text: str) -> list[dict]:
    rows = []
    for m in re.finditer(r"^\|\s*(\d+)\s*\|\s*(\w*)\s*\|\s*(\w*)\s*\|\s*(\w+)\s*\|\s*(.*?)\s*\|$", text, re.MULTILINE):
        rows.append(
            {
                "issue": int(m.group(1)),
                "filed": m.group(2),
                "old_ai": m.group(3) or None,
                "correct": m.group(4),
                "why": m.group(5),
            }
        )
    return rows


def ask_one(repo: str, number: int, env: dict) -> dict:
    issue = json.loads(s.gh("api", f"repos/{repo}/issues/{number}"))
    body = issue.get("body") or ""
    report = s.report_of(body)
    log = s.play_log_of(body)
    prompt = INSTRUCTIONS + s.model_input(report, log)
    saved = s.SCHEMA
    s.SCHEMA = SCHEMA  # ask() and ask_openrouter() read the module's schema
    try:
        fields, model, why = s.summarise(prompt, env, image=s.screenshot_of(repo, report))
    finally:
        s.SCHEMA = saved
    return {
        "has_play_log": bool(log),
        "has_state": bool(report.get("state")),
        "has_words": bool(str(report.get("description", "")).strip()),
        "model": model,
        "area": (fields or {}).get("suggested_area"),
        "confidence": (fields or {}).get("confidence"),
        "summary": (fields or {}).get("summary"),
        "error": None if fields else why,
    }


def score(rows: list[dict]) -> str:
    done = [r for r in rows if r.get("area")]
    out = []

    def acc(rs: list[dict]) -> str:
        if not rs:
            return "n/a"
        ok = sum(r["area"] == r["correct"] for r in rs)
        return f"{ok}/{len(rs)} ({100 * ok // len(rs)}%)"

    out.append(f"answered: {len(done)}/{len(rows)}")
    out.append(f"model right: {acc(done)}")
    out.append(f"player's pick right: {sum(r['filed'] == r['correct'] for r in done)}/{len(done)}")
    out.append(f"with a play log: {acc([r for r in done if r['has_play_log']])}")
    out.append(f"without: {acc([r for r in done if not r['has_play_log']])}")
    out.append("per correct area:")
    for a in sorted({r["correct"] for r in done}):
        out.append(f"  {a}: {acc([r for r in done if r['correct'] == a])}")
    out.append("calibration (confidence band: right/answered):")
    for lo, hi in ((0, 0.5), (0.5, 0.7), (0.7, 0.85), (0.85, 0.95), (0.95, 1.01)):
        band = [r for r in done if isinstance(r["confidence"], (int, float))
                and lo <= r["confidence"] < hi]
        out.append(f"  {lo:.2f}-{min(hi, 1):.2f}: {acc(band)}")
    out.append("misses:")
    for r in done:
        if r["area"] != r["correct"]:
            out.append(f"  #{r['issue']}: said {r['area']} ({r['confidence']}), key {r['correct']}"
                       f" ({r['why']})")
    return "\n".join(out)


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(prog="issue_summary.study", description=__doc__)
    p.add_argument("--repo", required=True)
    p.add_argument("--only", default="", help="comma-separated issue numbers")
    p.add_argument("--out", default=".", help="where study.json goes")
    p.add_argument("--wait", type=float, default=7.0, help="seconds between reports (free-tier rate limits)")
    a = p.parse_args(argv)
    rows = key_rows(KEY.read_text())
    if a.only:
        want = {int(x) for x in a.only.split(",")}
        rows = [r for r in rows if r["issue"] in want]
    env = dict(os.environ)
    for i, r in enumerate(rows):
        if i:
            time.sleep(a.wait)
        r.update(ask_one(a.repo, r["issue"], env))
        print(f"#{r['issue']}: {r['area']} ({r['confidence']}) key {r['correct']} {r['model'] or r['error']}",
              file=sys.stderr)
    Path(a.out, "study.json").write_text(json.dumps(rows, indent=1))
    print(score(rows))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
