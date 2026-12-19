#!/usr/bin/env bash
# Survey a map pack for places a car or a walker gets hurt or stuck (add-map-survey).
# usage: scripts/map-survey.sh <pack, e.g. ottawa-centretown> [--near x,z,radius]
# Writes build/survey/<pack>/<YYYYmmdd-HHMMSS>/: hits-geometry.jsonl, summary.json, summary.md,
# and diff.md against the pack's previous run. Read summary.md; open a spot in the game with
# the map legend's Map problems (Tester options).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT_BIN:-godot}"
PACK="${1:?usage: map-survey.sh <pack> [--near x,z,radius]}"
shift
NEAR=""
while [ $# -gt 0 ]; do
  case "$1" in
    --near) NEAR="$2"; shift 2 ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
done
ID="$PACK"
case "$ID" in code430.*) PACK="${ID#code430.}" ;; *) ID="code430.$PACK" ;; esac
BASE="$ROOT/build/survey/$PACK"
# The newest run that finished (has its summary): a run that failed part way is no baseline.
PREV=""
for d in $(ls -1d "$BASE"/2* 2>/dev/null | sort -r); do
  [ -f "$d/summary.json" ] && { PREV="$d"; break; }
done
OUT="$BASE/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT"
# A failed run leaves no directory behind.
trap '[ -f "$OUT/summary.json" ] || rm -f "$OUT"/hits-*.jsonl "$OUT"/summary.md; rmdir "$OUT" 2>/dev/null || true' EXIT
echo "==> geometry pass: $ID"
"$GODOT" --headless --path "$ROOT/game" -s res://world/build/map_survey.gd -- "$ID" "$OUT/hits-geometry.jsonl" ${NEAR:+"$NEAR"} \
  2>&1 | grep -E '^survey: \{|ERROR' || true
[ -f "$OUT/hits-geometry.jsonl" ] || { echo "the geometry pass wrote nothing" >&2; exit 1; }
echo "==> summary"
( cd "$ROOT/tools" && uv run --frozen python -m survey "$OUT" --pack "$PACK" ${PREV:+--previous "$PREV"} )
echo "$OUT/summary.md"
