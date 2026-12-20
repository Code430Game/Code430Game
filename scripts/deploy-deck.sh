#!/usr/bin/env bash
# Copies build/linux to the Steam Deck over SSH (key-based login as `deck`).
# Usage: scripts/deploy-deck.sh [host] [--allow-pack-changes] [--pack <id>] [--no-prewarm]
# Prewarms the Centretown and proving-ground layouts on the Deck unless a pack is specified.
# Requires a prior scripts/package-linux.sh. Uses rsync when the Deck has it, scp otherwise.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOST=""
pack_options=()
warm_packs=()
prewarm=true
while [ $# -gt 0 ]; do
  case "$1" in
    --allow-pack-changes) pack_options=(--allow-pack-changes); shift ;;
    --pack)
      [[ "${2:-}" =~ ^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$ ]] || { echo "invalid --pack id" >&2; exit 2; }
      warm_packs+=("$2")
      shift 2
      ;;
    --no-prewarm) prewarm=false; shift ;;
    -*) echo "unknown option $1" >&2; exit 2 ;;
    *)
      [ -z "$HOST" ] || { echo "unexpected argument $1" >&2; exit 2; }
      HOST="$1"
      shift
      ;;
  esac
done
if [ ${#warm_packs[@]} -eq 0 ]; then
  warm_packs=(code430.ottawa-centretown code430.proving-ground)
fi
HOST="${HOST:-steamdeck.local}"
DEST="Games/code430"
SRC="$ROOT/build/linux/"
[ -x "$SRC/code430.x86_64" ] || { echo "no build at $SRC; run scripts/package-linux.sh first" >&2; exit 1; }
( cd "$ROOT/tools" && uv run python -m pack_tools lock guard --packs "$SRC/packs" ${pack_options[@]+"${pack_options[@]}"} )
ssh -o ConnectTimeout=10 "deck@$HOST" "mkdir -p ~/$DEST" || { echo "Deck at $HOST not reachable" >&2; exit 1; }
if ssh "deck@$HOST" 'command -v rsync >/dev/null'; then
  rsync -az --delete "$SRC" "deck@$HOST:$DEST/"
else
  scp -r "$SRC"* "deck@$HOST:$DEST/"
fi
ssh "deck@$HOST" "chmod +x ~/$DEST/code430.x86_64 && ls -la ~/$DEST && du -sh ~/$DEST"
echo "deployed to deck@$HOST:~/$DEST"

if $prewarm; then
  for pack in "${warm_packs[@]}"; do
    echo "deploy-deck: prewarming $pack"
    output="$(ssh -o ConnectTimeout=10 "deck@$HOST" "cd ~/$DEST && printf 'deployed pack root: %s/packs\n' \"\$PWD\" && timeout 600s ./code430.x86_64 --headless -- --prewarm-facades --preset=deck --pack=$pack")" || {
      printf '%s\n' "$output" >&2
      echo "deploy-deck: facade prewarm failed for $pack" >&2
      exit 1
    }
    printf '%s\n' "$output"
    if ! [[ "$output" == *"facade prewarm: $pack,"* ]]; then
      echo "deploy-deck: no facade prewarm result for $pack" >&2
      exit 1
    fi
    deployed_source="$(cd "$ROOT/tools" && uv run python -c '
import json
import pathlib
import sys

for path in pathlib.Path(sys.argv[1]).glob("*/pack.json"):
    manifest = json.loads(path.read_text())
    if manifest["id"] == sys.argv[2]:
        print(manifest["version"], path.parent.name)
        break
' "$SRC/packs" "$pack")"
    deployed_root="$(sed -n 's/^deployed pack root: //p' <<< "$output")"
    warmed_source="$(sed -n 's/^facade prewarm source: //p' <<< "$output")"
    deployed_version="${deployed_source%% *}"
    warmed_version="${warmed_source%% *}"
    deployed_path="$deployed_root/${deployed_source#* }"
    warmed_path="${warmed_source#* }"
    if [ -z "$deployed_version" ] || [ -z "$warmed_version" ] || [ "$warmed_version" != "$deployed_version" ]; then
      echo "deploy-deck: warning: $pack warmed version ${warmed_version:-unknown}, deployed version ${deployed_version:-missing}" >&2
    elif [ "$warmed_path" != "$deployed_path" ]; then
      echo "deploy-deck: warning: $pack warmed from $warmed_path, deployed at $deployed_path" >&2
    fi
  done
fi
