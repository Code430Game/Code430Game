import argparse
import sys
from pathlib import Path

from .check import check_tasks, read_sessions

ROOT = Path(__file__).resolve().parents[2]


def main() -> int:
    parser = argparse.ArgumentParser(prog="python -m playlog")
    commands = parser.add_subparsers(dest="command", required=True)
    check = commands.add_parser("check", help="check open OpenSpec tasks against session logs")
    check.add_argument("--logs", type=Path, default=ROOT / "build/playlog")
    check.add_argument("--changes", type=Path, default=ROOT / "openspec/changes")
    check.add_argument("--tick", action="store_true", help="tick seen tasks and add evidence")
    args = parser.parse_args()
    try:
        sessions = read_sessions(args.logs)
        check_tasks(args.changes, sessions, tick=args.tick)
    except (OSError, ValueError) as error:
        print(f"playlog: {error}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
