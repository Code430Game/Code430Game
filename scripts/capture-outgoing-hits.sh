#!/usr/bin/env bash
# Usage: scripts/capture-outgoing-hits.sh [--mute] [--dry-run]
# Headless dry runs exercise the fixture without reading back a window.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export HOME_REAL=${HOME_REAL:-$HOME}
GODOT=${GODOT_BIN:-godot}
CAPTURE_TIMEOUT_S=${CAPTURE_TIMEOUT_S:-150}
OUT="$ROOT/build/outgoing-hits"
display=(--windowed --resolution 1280x800)
capture=()
for arg in "$@"; do
  case "$arg" in
    --mute) ;;
    --dry-run) display=(--headless); capture=(--dry-run) ;;
    *) echo "usage: $0 [--mute] [--dry-run]" >&2; exit 2 ;;
  esac
done

# Use Python so macOS runs don't need GNU timeout.
run_capture() {
  python3 - "$CAPTURE_TIMEOUT_S" "$@" <<'PY'
import subprocess
import sys

try:
    result = subprocess.run(sys.argv[2:], timeout=float(sys.argv[1]))
except subprocess.TimeoutExpired:
    print(f"Godot capture timed out after {sys.argv[1]} seconds.", file=sys.stderr)
    sys.exit(124)
sys.exit(result.returncode)
PY
}

mkdir -p "$OUT" "$ROOT/.codex-home"
if ! HOME=$PWD/.codex-home UV_CACHE_DIR=$HOME_REAL/.cache/uv \
  "$GODOT" --headless --path game --import --quit >"$OUT/import.log" 2>&1; then
  echo "Godot import failed. See $OUT/import.log" >&2
  exit 1
fi
failed=0
for tone in clean gritty dystopia; do
  HOME=$PWD/.codex-home UV_CACHE_DIR=$HOME_REAL/.cache/uv \
    run_capture "$GODOT" "${display[@]}" --path game --fixed-fps 60 \
    --script "$ROOT/scripts/capture_outgoing_hits.gd" -- \
    --pack=code430.proving-ground --preset=deck --mute --traffic=0 --peds=0 --parking-occupancy=0 \
    --time=12 --weather=clear --weather-seed=430 "--tone=$tone" "--capture-out=$OUT" ${capture[@]+"${capture[@]}"} || {
    echo "Capture failed for $tone (exit $?). See $OUT." >&2
    failed=1
  }
done
if (( failed )); then
  exit 1
fi
echo "Replay complete. See $OUT."
