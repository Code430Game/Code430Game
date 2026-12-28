#!/usr/bin/env bash
# Runs the same checks as .github/workflows/ci.yml on this machine.
# Usage: scripts/ci-local.sh [--export] [--quiet]   (CI_GAME_TEST_JOBS=1 runs the game tests in one process)
#   --export  also export the Linux build (needs export templates for the pinned Godot version).
#   --quiet   one line per step; each step's full output goes to build/ci/<step>.log. On a
#             failure it prints what failed (failing tests with their messages), the log to
#             read and the command to rerun just that. Made for agents, whose token budget
#             pays for every line of output they read. CI_QUIET=1 does the same.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT_BIN:-godot}"
PINNED="$(cat "$ROOT/.godot-version")"
DO_EXPORT=false
QUIET="${CI_QUIET:-0}"
for arg in "$@"; do
  case "$arg" in
    --export) DO_EXPORT=true ;;
    --quiet) QUIET=1 ;;
    *) echo "unknown option $arg (use --export, --quiet)" >&2; exit 2 ;;
  esac
done
LOGS="$ROOT/build/ci"
GDUNIT_RUN=(--headless --path . -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd --ignoreHeadlessMode -c)

step() { printf "\n\033[1;34m==> %s\033[0m\n" "$*"; }

# The checks, one function each, so both modes run exactly the same commands.
check_godot_version() {
  local actual
  actual="$("$GODOT" --version | head -1)"
  case "$actual" in
    "${PINNED%-stable}".stable*) echo "ok: $actual" ;;
    *) echo "WARNING: godot reports '$actual', expected $PINNED" ;;
  esac
}
check_packs() {
  "$ROOT/scripts/fetch-packs.sh" || return $?
  ( cd "$ROOT/tools" && uv run python -m pack_tools lock check )
}
check_python() {
  "$ROOT/scripts/fetch-art.sh" || return $?  # the clip baker's up-to-date test reads the libraries
  ( cd "$ROOT/tools" && uv sync --frozen --quiet && uv run ruff check . && uv run ruff format --check . && uv run pytest -q )
}
check_art() { "$ROOT/scripts/check-third-party.sh"; }
check_manifests() { ( cd "$ROOT/tools" && uv run python -m pack_tools ../packs ); }
check_openspec() {
  if command -v openspec >/dev/null 2>&1; then
    ( cd "$ROOT" && openspec validate --strict --all --no-interactive )
  else
    echo "SKIPPED: openspec is not installed (npm install -g @fission-ai/openspec@$(cat "$ROOT/.openspec-version")); CI runs this step"
  fi
}
# The suites run in several Godot processes at once (scripts/run-game-tests.py; CI_GAME_TEST_JOBS
# sets how many). It exits 0 on success and 101 when tests passed but left orphan nodes. Orphans
# fail the run: they once piled up to 2,197 unnoticed. gdunit.log joins the processes' logs.
check_gdunit() {
  ( cd "$ROOT/game" && "$GODOT" --headless --path . --import --quit >/dev/null 2>&1 )
  local status=0
  GODOT_BIN="$GODOT" python3 "$ROOT/scripts/run-game-tests.py" || status=$?
  cat "$ROOT"/build/ci/gdunit-*.log
  case "$status" in
    0) ;;
    101) echo "gdUnit: tests passed but left orphan nodes; free them (auto_free) and rerun" ;;
    *) echo "gdUnit failed with exit code $status" ;;
  esac
  return "$status"
}

# What a failed step prints in quiet mode: enough to know what broke and how to look closer.
explain_python() {
  local log=$1
  grep -E "^(FAILED|ERROR) |^E  |would reformat|^[^ ]+\.py:[0-9]+:[0-9]+: [A-Z]+[0-9]+" "$log" | head -30 || true
  echo "  rerun one test: (cd tools && uv run pytest -q <path>::<test>)"
}
explain_gdunit() {
  local log=$1
  grep -E "^(shard|NO RESULT)" "$log" || true
  sed 's/\x1b\[[0-9;]*m//g' "$log" | grep -E " > test_[A-Za-z0-9_]+ FAILED" | sed -E 's/^ +//' | head -20 || true
  python3 - "$ROOT"/game/reports/shards/*/report_*/results.xml <<'PY'
import os, sys, xml.etree.ElementTree as ET
for path in filter(os.path.exists, sys.argv[1:]):
    for case in ET.parse(path).iter("testcase"):
        for f in case.findall("failure"):
            text = " ".join((f.text or f.get("message") or "").split())
            print(f"  {case.get('classname', '')} > {case.get('name')}: {text[:300]}")
PY
  grep -E "^SCRIPT ERROR|Parse Error" "$log" | sort | uniq -c | sort -rn | head -5 || true
  echo "  rerun one suite: (cd game && $GODOT ${GDUNIT_RUN[*]} -a res://tests/<file>.gd)"
  echo "  context in the log: grep -n -A12 '<test name> FAILED' $log"
}
explain_tail() { tail -25 "$1"; }

# Quiet mode: run a check into its log, print one line, explain a failure, keep the exit status.
run_quiet() {
  local name=$1 slug=$2 fn=$3 explain=$4 log status start
  log="$LOGS/$slug.log"
  start=$SECONDS
  status=0
  "$fn" >"$log" 2>&1 || status=$?
  if [ "$status" -eq 0 ]; then
    printf "ok    %-36s %4ss\n" "$name" "$((SECONDS - start))"
    return 0
  fi
  printf "FAIL  %-36s %4ss  (exit %s, log %s)\n" "$name" "$((SECONDS - start))" "$status" "${log#"$ROOT"/}"
  "$explain" "$log"
  exit "$status"
}

STEPS=(
  "Godot version (pinned $PINNED)|godot|check_godot_version|explain_tail"
  "Locked packs|packs|check_packs|explain_tail"
  "Python tools: ruff + pytest|python|check_python|explain_python"
  "Third-party art|art|check_art|explain_tail"
  "Pack manifests|manifests|check_manifests|explain_tail"
  "OpenSpec validate --strict|openspec|check_openspec|explain_tail"
  "gdUnit4 (headless)|gdunit|check_gdunit|explain_gdunit"
)

if [ "$QUIET" = "1" ]; then
  mkdir -p "$LOGS"
  for entry in "${STEPS[@]}"; do
    IFS='|' read -r name slug fn explain <<<"$entry"
    run_quiet "$name" "$slug" "$fn" "$explain"
  done
  if $DO_EXPORT; then
    mkdir -p "$ROOT/build/linux"
    export_linux() { ( cd "$ROOT/game" && "$GODOT" --headless --path . --export-release "Linux" ../build/linux/code430.x86_64 ); }
    run_quiet "Linux export" export export_linux explain_tail
  fi
  echo "All checks passed (logs in build/ci/)"
  exit 0
fi

for entry in "${STEPS[@]}"; do
  IFS='|' read -r name slug fn explain <<<"$entry"
  step "$name"
  if [ "$fn" = check_gdunit ]; then
    # Full mode keeps the summary lines only, as before, without the engine's noise.
    set +e
    GD_OUT="$(check_gdunit 2>&1)"
    GD_STATUS=$?
    set -e
    # The whole output is kept, so a crash shows which suite it was in.
    mkdir -p "$ROOT/build/ci"
    printf "%s\n" "$GD_OUT" > "$ROOT/build/ci/gdunit.log"
    printf "%s\n" "$GD_OUT" | grep -vE "remote port number|Remote Debugger|triangulation failed|renderer_canvas_cull" \
      | grep -E "^shard|^NO RESULT|suites in|Overall Summary|FAILED|ERROR|Executed test|orphan nodes|gdUnit failed|crashed with signal|BACKTRACE" || true
    [ "$GD_STATUS" -eq 0 ] || echo "full gdUnit output: build/ci/gdunit.log"
    [ "$GD_STATUS" -eq 0 ] || exit "$GD_STATUS"
  else
    "$fn"
  fi
done

if $DO_EXPORT; then
  step "Linux export"
  mkdir -p "$ROOT/build/linux"
  ( cd "$ROOT/game" && "$GODOT" --headless --path . --export-release "Linux" ../build/linux/code430.x86_64 2>&1 | tail -2 )
  ls -la "$ROOT/build/linux"
fi

step "All checks passed"
