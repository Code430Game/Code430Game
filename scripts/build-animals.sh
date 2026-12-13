#!/usr/bin/env bash
# Rebuilds game/assets/animals/ (pug.glb, cat.glb and cat_coats/*.png) from art/quaternius/
# farm_animals and art/j_toastie/cat with tools/animal_kit (add-story-pack). Run
# scripts/fetch-art.sh first. Needs Blender (BLENDER=/path/to/blender, else the macOS app or PATH).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BLENDER="${BLENDER:-}"
if [[ -z "$BLENDER" ]]; then
  if [[ -x /Applications/Blender.app/Contents/MacOS/Blender ]]; then
    BLENDER=/Applications/Blender.app/Contents/MacOS/Blender
  else
    BLENDER="$(command -v blender || true)"
  fi
fi
[[ -x "$BLENDER" ]] || { echo "Blender not found: set BLENDER=/path/to/blender" >&2; exit 1; }
for kit in pug cat; do
  # --disable-autoexec: the source .blend is third-party; its scripts never run
  "$BLENDER" -b --factory-startup --disable-autoexec --python-exit-code 1 \
    -P "$ROOT/tools/animal_kit/build_$kit.py" -- "$ROOT" 2>&1 | grep -E "animal_kit|Error|Traceback|^  File" || true
done
