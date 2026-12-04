#!/usr/bin/env bash
# Usage: scripts/capture-incoming-hits.sh [--dry-run]
# Saves paired PNGs from the original revision and this worktree in build/incoming-hits/.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export HOME_REAL=$HOME
GODOT=${GODOT_BIN:-godot}
BASELINE=238ee8ddb803d3d890d07e99751ebf4df3317dec
OUT="$ROOT/build/incoming-hits"
BEFORE="$OUT/baseline-source"
MODE=${1:-}
case "$MODE" in
  '') display=(--windowed --resolution 1280x800) ;;
  --dry-run) display=(--headless) ;;
  *) echo "usage: $0 [--dry-run]" >&2; exit 2 ;;
esac

mkdir -p "$BEFORE" "$OUT/before" "$OUT/after" "$PWD/.codex-home"
git archive "$BASELINE" game | tar -xf - -C "$BEFORE"
if [[ ! -e "$BEFORE/packs" ]]; then
  ln -s "$ROOT/packs" "$BEFORE/packs"
fi

for revision in before after; do
  project="$ROOT/game"
  if [[ "$revision" == before ]]; then
    project="$BEFORE/game"
  fi
  import_log="$OUT/$revision/import.log"
  if ! HOME=$PWD/.codex-home UV_CACHE_DIR=$HOME_REAL/.cache/uv \
    "$GODOT" --headless --path "$project" --import --quit >"$import_log" 2>&1; then
    echo "Godot import failed. See $import_log" >&2
    exit 1
  fi
  for tone in clean gritty dystopia; do
    HOME=$PWD/.codex-home UV_CACHE_DIR=$HOME_REAL/.cache/uv \
      "$GODOT" "${display[@]}" --path "$project" --fixed-fps 60 \
      --script "$ROOT/scripts/capture_incoming_hits.gd" -- \
      --pack=code430.proving-ground --preset=deck --mute --traffic=0 --peds=0 --parking-occupancy=0 \
      --time=12 --weather=clear --weather-seed=430 "--tone=$tone" \
      "--capture-out=$OUT/$revision" "--capture-revision=$revision" "${MODE:-"--capture-png"}"
  done
done
echo "Replay complete. See $OUT."
