#!/usr/bin/env bash
# Usage: scripts/capture-interiors.sh [--mute]
# Captures the proving ground's For Lease front and its back room.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export HOME_REAL=${HOME_REAL:-$HOME}
GODOT=${GODOT_BIN:-godot}
OUT="$ROOT/build/interiors"
audio=()
for arg in "$@"; do
  case "$arg" in
    --mute) audio=(--mute) ;;
    *) echo "usage: $0 [--mute]" >&2; exit 2 ;;
  esac
done

mkdir -p "$OUT" "$ROOT/.codex-home"
if ! HOME=$PWD/.codex-home UV_CACHE_DIR=$HOME_REAL/.cache/uv \
  "$GODOT" --headless --path game --import --quit >"$OUT/import.log" 2>&1; then
  echo "Godot import failed. See $OUT/import.log" >&2
  exit 1
fi

if ! HOME=$PWD/.codex-home UV_CACHE_DIR=$HOME_REAL/.cache/uv \
  "$GODOT" --windowed --resolution 1280x800 --path game --fixed-fps 60 \
  --script "$ROOT/scripts/capture_interiors.gd" -- \
  --pack=code430.proving-ground --preset=deck --spawn-at-door \
  --traffic=0 --peds=0 --parking-occupancy=0 --time=12 --weather=clear \
  --weather-seed=430 "--capture-out=$OUT" ${audio[@]+"${audio[@]}"} >"$OUT/capture.log" 2>&1; then
  echo "Interior capture failed. See $OUT/capture.log" >&2
  exit 1
fi
echo "Interior screenshots saved to $OUT."
