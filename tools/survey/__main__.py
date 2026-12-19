"""python -m survey RUN_DIR [--previous RUN_DIR] [--pack NAME]

RUN_DIR holds hits*.jsonl from the survey passes; writes summary.json, summary.md and, with a
previous run, diff.md into it.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

from survey.spots import diff, diff_md, load_hits, merge, summary_md


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(prog="survey", description=__doc__)
    p.add_argument("run_dir", type=Path)
    p.add_argument("--previous", type=Path)
    p.add_argument("--pack", default="")
    a = p.parse_args(argv)
    files = sorted(a.run_dir.glob("hits*.jsonl"))
    if not files:
        # No pass wrote anything: a failed run, not a clean map. (An empty file is a clean pass.)
        print(f"no hits*.jsonl in {a.run_dir}: did the survey pass run?", file=sys.stderr)
        return 1
    hits: list[dict] = []
    for f in files:
        hits += load_hits(f)
    spots = merge(hits)
    pack = a.pack or a.run_dir.parent.name
    (a.run_dir / "summary.json").write_text(json.dumps({"pack": pack, "spots": spots}, indent=1))
    (a.run_dir / "summary.md").write_text(summary_md(pack, spots))
    print(f"{len(hits)} hits, {len(spots)} spots -> {a.run_dir / 'summary.md'}")
    if a.previous is not None and (a.previous / "summary.json").exists():
        old = json.loads((a.previous / "summary.json").read_text())["spots"]
        added, gone = diff(old, spots)
        (a.run_dir / "diff.md").write_text(diff_md(pack, added, gone))
        print(f"{len(added)} new, {len(gone)} gone since {a.previous}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
