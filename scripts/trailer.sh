#!/usr/bin/env bash
# Renders the trailer's scenarios (add-trailer-scenarios) with Godot's Movie Maker.
# Usage: scripts/trailer.sh render <version> [scenario ...]   (default: every scenario)
#        scripts/trailer.sh clips <version>
#   clips: each render trimmed to its scene (the sidecar's start and end frames) as an H.264
#   MP4 in build/trailer/<version>/clips/, for watching and for the edit.
#   Writes build/trailer/<version>/<scenario>-<style>.avi (or -live for a scenario that switches
#   style itself), a .json sidecar (the frame the scenario starts on), a .log and its stills.
#   The cast comes from trailer/cast.json; a version without one is cast there first.
# Video is 1920x1080 whatever the window: project.godot sets the viewport for Movie Maker
# only (the `movie` feature tag), so a window clipped by the screen does not squash it.
# Env: GODOT_BIN, TRAILER_PRESET (default high),
#      RENDER_TIMEOUT_S (default 1200 per render).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
GODOT=${GODOT_BIN:-godot}
PRESET=${TRAILER_PRESET:-high}
TIMEOUT_S=${RENDER_TIMEOUT_S:-1200}

usage() { echo "usage: $0 render <version> [scenario ...] | clips <version>" >&2; exit 2; }
MODE=${1:-}
VERSION=${2:-}
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || usage
shift 2
OUT="$ROOT/build/trailer/$VERSION"

if [ "$MODE" = "clips" ]; then
  command -v ffmpeg >/dev/null || { echo "clips needs ffmpeg on PATH" >&2; exit 1; }
  mkdir -p "$OUT/clips"
  for sidecar in "$OUT"/*.json; do
    base="${sidecar%.json}"
    [ -f "$base.avi" ] || continue
    read -r start end < <(python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d["start_frame"], d.get("end_frame", 10**9))' "$sidecar")
    clip="$OUT/clips/$(basename "$base").mp4"
    rm -f "$OUT/clips/.done"
    ffmpeg -v error -y -i "$base.avi" -vf "trim=start_frame=$start:end_frame=$end,setpts=PTS-STARTPTS" \
      -af "atrim=start=$(python3 -I -c "print($start/60)"):end=$(python3 -I -c "print($end/60)"),asetpts=PTS-STARTPTS" \
      -c:v libx264 -crf 18 -preset medium -pix_fmt yuv420p -c:a aac -b:a 192k "$clip"
    echo "$clip"
  done
  # Written only once every clip converted (set -e stops at a failed ffmpeg), so a build that
  # resumes after a failure converts again instead of trusting a half-filled clips/.
  touch "$OUT/clips/.done"
  exit 0
fi
[ "$MODE" = "render" ] || usage
SCENARIOS=("$@")
if [ ${#SCENARIOS[@]} -eq 0 ]; then
  for f in trailer/scenarios/*.json; do SCENARIOS+=("$(basename "$f" .json)"); done
fi
mkdir -p "$OUT" "$ROOT/.codex-home"

# A render runs in its own HOME so it never touches the player's saved settings.
"$GODOT" --headless --path game --import --quit >"$OUT/import.log" 2>&1 || { echo "import failed: $OUT/import.log" >&2; exit 1; }

render() {
  local name=$1 style=$2 tag=$3
  local base="$OUT/$name-$tag"
  local style_arg=()
  [ -n "$style" ] && style_arg=(--style="$style")
  echo "rendering $name ($tag)..."
  # A sidecar left by an earlier render would pass the completion check below for this one.
  rm -f "$base.json"
  if ! HOME="$ROOT/.codex-home" perl -e 'alarm shift; exec @ARGV' "$TIMEOUT_S" \
    "$GODOT" --windowed --path game --write-movie "$base.avi" --fixed-fps 60 \
    res://scenes/scenario_player.tscn -- --scenario="../trailer/scenarios/$name.json" ${style_arg[@]+"${style_arg[@]}"} \
    --preset="$PRESET" --cast-version="$VERSION" --cast="$ROOT/trailer/cast.json" \
    --sidecar="$base.json" --stills="$OUT/stills/$name-$tag" --trace=1 >"$base.log" 2>&1; then
    # Ended by the player's quit watchdog after the scene finished: the video is complete.
    if ! grep -q '"end_frame"' "$base.json" 2>/dev/null; then
      echo "render failed: $base.log" >&2
      return 1
    fi
  fi
  grep "^scenario:" "$base.log" | grep -v camera | tail -3
}

status=0
for name in "${SCENARIOS[@]}"; do
  file="trailer/scenarios/$name.json"
  [ -f "$file" ] || { echo "no scenario $file" >&2; status=1; continue; }
  styles=$(python3 -I -c 'import json,sys; print(" ".join(json.load(open(sys.argv[1])).get("styles", [])))' "$file")
  if [ -z "$styles" ]; then
    render "$name" "" live || status=1
  else
    for s in $styles; do render "$name" "$s" "$s" || status=1; done
  fi
done
exit $status
