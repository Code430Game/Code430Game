"""python -m issue_summary --repo OWNER/NAME --issue N [--dry-run]"""

from __future__ import annotations

import argparse
import sys

from issue_summary.summary import run


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(prog="issue_summary", description=__doc__)
    p.add_argument("--repo", required=True)
    p.add_argument("--issue", type=int, required=True)
    p.add_argument("--dry-run", action="store_true", help="print the card instead of posting")
    a = p.parse_args(argv)
    return run(a.repo, a.issue, a.dry_run)


if __name__ == "__main__":
    sys.exit(main())
