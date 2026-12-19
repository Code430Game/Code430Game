#!/usr/bin/env bash
# Builds the whole trailer for a release in one go (add-trailer-scenarios): the narration, every
# scenario's render and clips, the radio station it tunes through, the logo end card, the cut
# and a 720p copy. Steps whose output already exists are skipped, so a rerun after a failure
# picks up where it stopped; pass --fresh to re-render the scenes.
# Usage: scripts/trailer-build.sh <version> [--fresh] [--music <redline mp3>]
#   Output: build/trailer/<version>/cuts/trailer-<version>.mp4 (and -720p.mp4).
#   Needs: Godot (GODOT_BIN), ffmpeg and python3 with Pillow on PATH, the music repo checked
#   out beside this one (code430-music), and network once for the Kokoro voice model.
# Watch the cut before uploading it; check each scene's still in build/trailer/<version>/stills.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"; cd "$ROOT"
VERSION="${1:?usage: scripts/trailer-build.sh <version> [--fresh] [--music <mp3>]}"; shift
FRESH=0
MUSIC="$ROOT/../code430-music/redline/renders/accepted/redline-synth3.mp3"
while [ $# -gt 0 ]; do
  case "$1" in
    --fresh) FRESH=1 ;;
    --music) MUSIC="$2"; shift ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
  shift
done
GODOT_BIN="${GODOT_BIN:-godot}"
export GODOT_BIN RENDER_TIMEOUT_S="${RENDER_TIMEOUT_S:-900}"
[ -s "$MUSIC" ] || { echo "music not found: $MUSIC (pass --music)" >&2; exit 1; }
OUT="$ROOT/build/trailer/$VERSION"
mkdir -p "$OUT/cuts" "$OUT/logo" "$OUT/radio"
step() { echo "== $1 $(date +%T)"; }

step voice
VC="${CODE430_VOICE_CACHE:-$HOME/.cache/code430-voice}"; mkdir -p "$VC/model"
# .installed is written only after pip succeeds: a venv whose install failed is retried.
[ -f "$VC/venv/.installed" ] || { python3 -m venv "$VC/venv" && "$VC/venv/bin/pip" -q install kokoro-onnx soundfile && touch "$VC/venv/.installed"; }
for f in kokoro-v1.0.onnx voices-v1.0.bin; do
  [ -s "$VC/model/$f" ] || curl -fsSL -A "code430-voice-build/0.1" -o "$VC/model/$f" \
    "https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/$f"
done
VO="$OUT/voice"; mkdir -p "$VO"
# .done is written only after every line is made, so a run that stopped part way makes them again.
if [ ! -f "$VO/.done" ]; then
  "$VC/venv/bin/python" -I trailer/voice/make_voice.py \
    trailer/voice/script.json "$VC/model" "$VO/trailer-voice.mp3" "$VO/parts"
  touch "$VO/.done"
fi

step render
SCENES=()
for f in trailer/scenarios/*.json; do SCENES+=("$(basename "$f" .json)"); done
# A scene is done when every render it makes (one per style, or one "live") has its video and
# a sidecar with an end frame: an interrupted render, or one style of three, is rendered again.
rendered() {
  local s=$1 tags
  tags=$(python3 -I -c 'import json,sys; print(" ".join(json.load(open(sys.argv[1])).get("styles", [])) or "live")' "trailer/scenarios/$s.json")
  for t in $tags; do
    [ -s "$OUT/$s-$t.avi" ] && grep -q '"end_frame"' "$OUT/$s-$t.json" 2>/dev/null || return 1
  done
}
TODO=()
for s in "${SCENES[@]}"; do
  if [ "$FRESH" = 1 ] || ! rendered "$s"; then TODO+=("$s"); fi
done
[ ${#TODO[@]} -eq 0 ] || bash scripts/trailer.sh render "$VERSION" "${TODO[@]}"
if [ ${#TODO[@]} -gt 0 ] || [ ! -f "$OUT/clips/.done" ]; then bash scripts/trailer.sh clips "$VERSION" >/dev/null; fi

step radio
# The station the intro's dial tunes through (Hilltop); the radio only plays while driving.
if [ ! -s "$OUT/radio/hilltop.wav" ]; then
  "$GODOT_BIN" --windowed --path game -- --drive --radio=code430.base.hilltop \
    --record-music="$OUT/radio/hilltop.wav" --benchmark=20 >/dev/null 2>&1 || true
  [ -s "$OUT/radio/hilltop.wav" ] || { echo "radio recording failed" >&2; exit 1; }
fi

step logo
[ -s "$OUT/logo/endcard.mp4" ] || python3 scripts/trailer_logo.py trailer/fonts/inter/Inter-wght.ttf "$OUT/logo/endcard.mp4" 6.2

step cut
CUT="$OUT/cuts/trailer-$VERSION.mp4"
python3 -I scripts/trailer_rough_cut.py "$OUT/clips" "$MUSIC" "$CUT" --vo "$VO/parts" --logo "$OUT/logo/endcard.mp4" | tail -3
ffmpeg -hide_banner -loglevel error -y -i "$CUT" -vf scale=-2:720 -c:v libx264 -crf 23 -c:a aac -b:a 160k "${CUT%.mp4}-720p.mp4"
step done
ls -la "$OUT/cuts/trailer-$VERSION"*.mp4
