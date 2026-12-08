#!/usr/bin/env bash
# Run the build that is on the Steam Deck with the given testbed flags, then bring back what
# it produced: the game's output, a screenshot of the last frame at 1280x800 and the play log.
# For Deck checks that need no person holding the Deck (a place looks right, an event fires).
# Usage: scripts/deck-run.sh --name <label> [--seconds N] [--host H] [--dry-run] -- <game flags>
#   --name     a short label for the run; results go to build/deck-run/<stamp>-<label>/
#   --seconds  how long the game runs before the screenshot and exit (default 12)
#              The clock starts with the process, so allow for the map load: the proving
#              ground loads in about a second, the joined Ottawa districts in about 25.
#   --host     SSH target (default $DECK_HOST or deck@steamdeck.local)
#   --dry-run  print the commands without connecting
# The game runs with --benchmark=N --preset=deck --mute plus your flags, so it quits by itself.
# Refuses to start while the game is already running on the Deck.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SSH="${DECK_SSH:-ssh}"
HOST="${DECK_HOST:-deck@steamdeck.local}"
DEST="${DECK_DEST:-Games/code430}"
NAME=""
SECONDS_LEN=12
DRY=false
HUNG=false
die() { echo "deck-run: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
  case "$1" in
    --name) NAME="${2:?--name needs a value}"; shift 2 ;;
    --seconds) SECONDS_LEN="${2:?}"; shift 2 ;;
    --host) HOST="${2:?}"; shift 2 ;;
    --dry-run) DRY=true; shift ;;
    -h|--help) awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"; exit 0 ;;
    --) shift; break ;;
    *) die "unknown argument: $1 (see --help)" ;;
  esac
done
[[ "$NAME" =~ ^[a-z0-9][a-z0-9-]*$ ]] || die "--name must be lower-case letters, digits and dashes"
[[ "$SECONDS_LEN" =~ ^[1-9][0-9]*$ ]] || die "--seconds must be a positive whole number"
[[ "$HOST" == *@* ]] || HOST="deck@$HOST"
for flag in "$@"; do
  [[ "$flag" =~ ^--[a-z-]+(=[A-Za-z0-9_.,:-]+)?$ ]] || die "not a plain game flag: $flag"
done

STAMP="$(date +%Y%m%d-%H%M%S)"
UNIT="code430-run-$STAMP-$NAME"
OUT="${DECK_RUN_OUT:-$ROOT/build/deck-run}/$STAMP-$NAME"
SHOT="/tmp/$UNIT.png"
LOG="/tmp/$UNIT.log"
MARK="/tmp/$UNIT.start"
FLAGS="--benchmark=$SECONDS_LEN --preset=deck --mute --screenshot=$SHOT $*"
PLAYLOG='${XDG_DATA_HOME:-$HOME/.local/share}/godot/app_userdata/Code 430/playlog'

remote() {
  if $DRY; then echo "[dry-run] $SSH $HOST $*"; return 0; fi
  "$SSH" -o ConnectTimeout=10 -o BatchMode=yes "$HOST" "$@"
}

if ! $DRY; then
  remote true >/dev/null 2>&1 || die "the Deck at $HOST is unreachable (asleep or off the network?)"
  if remote "ps -eo comm | grep -qi '^code430'"; then
    die "the game is running on the Deck; close it first"
  fi
  mkdir -p "$OUT"
fi
remote "touch $MARK && systemd-run --user --collect --unit=$UNIT --setenv=DISPLAY=:0 bash -c 'cd ~/$DEST && stdbuf -oL -eL ./code430.x86_64 --resolution 1280x800 -- $FLAGS > $LOG 2>&1'" >/dev/null
if $DRY; then
  remote "systemctl --user is-active $UNIT"
  remote "cat $LOG; cat $SHOT; newest play logs"
  exit 0
fi
waited=0
limit=$((SECONDS_LEN + 180))
sleep 5
while [ "$(remote "systemctl --user is-active $UNIT" 2>/dev/null || true)" = "active" ]; do
  if [ $waited -ge $limit ]; then
    # Keep what the run produced: a build that hangs on the way out has still done its work.
    remote "systemctl --user stop $UNIT" || true
    echo "deck-run: still running after ${limit}s; stopped it" >&2
    HUNG=true
    break
  fi
  sleep 4
  waited=$((waited + 5))
done
remote "cat $LOG" > "$OUT/run.log"
remote "cat $SHOT 2>/dev/null" > "$OUT/screenshot.png" || true
[ -s "$OUT/screenshot.png" ] || rm -f "$OUT/screenshot.png"
remote "cd \"$PLAYLOG\" 2>/dev/null && find . -name '*.jsonl' -newer $MARK -exec cat {} +" > "$OUT/playlog.jsonl" || true
remote "rm -f $LOG $SHOT $MARK" || true
echo "$OUT"
! $HUNG || exit 3
