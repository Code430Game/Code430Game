#!/usr/bin/env bash
# Copy Code 430's local Steam Deck play logs over SSH, then check open Deck tasks.
# Usage: scripts/deck-playlog.sh [host] [--dry-run] [--tick]
#   host       SSH target, default deck@steamdeck.local or $DECK_HOST (the deck user is implied)
#   --dry-run  print the transfer and check commands without connecting or writing files
#   --tick     tick tasks with evidence (the default only prints results)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$ROOT/build/playlog"
SSH="${DECK_SSH:-ssh}"
HOST=""
DRY=false
CHECK=(uv run --project "$ROOT/tools" --directory "$ROOT/tools" python -m playlog check --logs "$DEST" --changes "$ROOT/openspec/changes")

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY=true ;;
    --tick) CHECK+=(--tick) ;;
    -h|--help) awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"; exit 0 ;;
    -*) echo "deck-playlog: unknown option $1 (see --help)" >&2; exit 2 ;;
    *) [ -z "$HOST" ] || { echo "deck-playlog: unexpected argument $1" >&2; exit 2; }
       HOST="$1" ;;
  esac
  shift
done
HOST="${HOST:-${DECK_HOST:-deck@steamdeck.local}}"
[[ "$HOST" == *@* ]] || HOST="deck@$HOST"
REMOTE='logs="${XDG_DATA_HOME:-$HOME/.local/share}/godot/app_userdata/Code 430/playlog"
if [ -d "$logs" ]; then
  cd "$logs" || exit
  set -- ./*.jsonl
  if [ -f "$1" ]; then exec tar -cf - "$@"; fi
fi
exec tar -cf - -T /dev/null'
CONNECT=("$SSH" -o ConnectTimeout=10 -o BatchMode=yes -- "$HOST")
if $DRY; then
  printf '[dry-run] mkdir -p %q\n' "$DEST"
  printf '[dry-run]'; printf ' %q' "${CONNECT[@]}"
  printf " '%s' | tar -xf - (staged before copying to %s)\n" "$REMOTE" "$DEST"
  printf '[dry-run]'; printf ' %q' "${CHECK[@]}"; printf '\n'
  exit 0
fi

mkdir -p "$DEST"
STAGING="$(mktemp -d "$DEST/.pull.XXXXXX")"
trap 'rm -rf -- "$STAGING"' EXIT
if ! "${CONNECT[@]}" "$REMOTE" | tar -xf - -C "$STAGING"; then
  echo "deck-playlog: could not copy logs from $HOST" >&2
  exit 1
fi
for log in "$STAGING/"*.jsonl; do
  [ -f "$log" ] || continue
  mv -f -- "$log" "$DEST/"
done
"${CHECK[@]}"
