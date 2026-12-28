#!/usr/bin/env python3
"""Runs the gdUnit suites in several Godot processes at once (scripts/ci-local.sh calls this).

Each process ("shard") gets its own share of the suites, its own user folder (tests write
settings, caches and temporary files under user://) and its own log and report. Suites
marked FAST_CLOCK run in one extra process that doesn't wait for real time. Shares are
balanced with the times in game/tests/data/suite_seconds.json; a suite not listed there counts
as DEFAULT_SECONDS, so the file only needs refreshing (--save-times) when a slow suite appears.

Exit status: 0 when every suite passed; 101 when they passed but left orphan nodes; else 1.
A suite with no result in its shard's report fails the run, so a crash can't pass unnoticed.

Usage: scripts/run-game-tests.py [--jobs N] [--save-times] [--list]
  --jobs N      processes for the unmarked suites (default: CI_GAME_TEST_JOBS, else 3, or 1 below 4 cores)
  --save-times  after a passing run, record the suites slower than SAVE_ABOVE_S
  --list        print the shares and stop
The project must be imported first (godot --headless --path game --import).
"""

import argparse
import json
import os
import pathlib
import shutil
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

ROOT = pathlib.Path(__file__).resolve().parent.parent
GAME = ROOT / "game"
OUT = ROOT / "build" / "ci"
TIMES = GAME / "tests" / "data" / "suite_seconds.json"
DEFAULT_SECONDS = 1.0
SAVE_ABOVE_S = 2.0
ORPHANS = 101
# A suite with this comment only steps physics and frames. Such suites share one more process
# that steps the game 1/60 s per frame without waiting for the clock, so ten seconds of driving
# take as long as the CPU needs. Never mark a suite that waits on audio, a loading map or other
# worker threads: its frames, and its test timeouts, would run out before the work is done.
FAST_CLOCK = "# ci: fast clock"
FAST_ARGS = ["--fixed-fps", "60"]
GODOT_ARGS = [
    "--headless", "--path", ".", "-s", "-d", "--remote-debug", "tcp://127.0.0.1:0",
    "res://addons/gdUnit4/bin/GdUnitCmdTool.gd", "--ignoreHeadlessMode", "-c",
]


def find_suites() -> list[str]:
    """Every gdUnit suite under game/tests, as paths relative to game/, sorted."""
    found = [p for p in (GAME / "tests").rglob("*.gd") if "extends GdUnitTestSuite" in p.read_text(encoding="utf-8")]
    return sorted(p.relative_to(GAME).as_posix() for p in found)


def split(suites: list[str], seconds: dict[str, float], jobs: int) -> list[list[str]]:
    """Longest suite first, each to the share with the least work so far."""
    shares: list[list[str]] = [[] for _ in range(jobs)]
    load = [0.0] * jobs
    for suite in sorted(suites, key=lambda s: (-seconds.get(s, DEFAULT_SECONDS), s)):
        i = load.index(min(load))
        shares[i].append(suite)
        load[i] += seconds.get(suite, DEFAULT_SECONDS)
    return [sorted(s) for s in shares if s]


def shard_env(home: pathlib.Path) -> dict[str, str]:
    """An environment whose user:// lies under `home`: Godot reads HOME on macOS, XDG on Linux."""
    home.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ, HOME=str(home))
    for name, folder in (("XDG_DATA_HOME", "data"), ("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache")):
        env[name] = str(home / folder)
    return env


def read_results(folder: pathlib.Path) -> dict[str, float]:
    """Suite path (relative to game/) -> seconds, from the shard's results.xml."""
    done: dict[str, float] = {}
    for xml in folder.glob("report_*/results.xml"):
        for suite in ET.parse(xml).iter("testsuite"):
            path = f"{suite.get('package', '')}/{suite.get('name')}.gd".removeprefix("res://").lstrip("/")
            done[path] = float(suite.get("time", 0))
    return done


def main() -> int:
    cores = os.cpu_count() or 1
    default_jobs = int(os.environ.get("CI_GAME_TEST_JOBS") or (3 if cores >= 4 else 1))
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--jobs", type=int, default=default_jobs)
    parser.add_argument("--save-times", action="store_true")
    parser.add_argument("--list", action="store_true")
    args = parser.parse_args()

    seconds = json.loads(TIMES.read_text()) if TIMES.exists() else {}
    suites = find_suites()
    fast = [s for s in suites if FAST_CLOCK in (GAME / s).read_text(encoding="utf-8")]
    shares = [(share, []) for share in split([s for s in suites if s not in fast], seconds, max(args.jobs, 1))]
    if fast:
        shares.append((fast, FAST_ARGS))
    if args.list:
        for i, (share, _) in enumerate(shares, 1):
            print(f"shard {i}: {len(share)} suites, about {sum(seconds.get(s, DEFAULT_SECONDS) for s in share):.0f} s")
            print("\n".join(f"  {s}" for s in share))
        return 0

    reports = GAME / "reports" / "shards"
    shutil.rmtree(reports, ignore_errors=True)
    OUT.mkdir(parents=True, exist_ok=True)
    for old in OUT.glob("gdunit-*.log"):  # an earlier run may have used more processes
        old.unlink()
    godot = os.environ.get("GODOT_BIN", "godot")
    started = time.monotonic()
    running = []
    logs = []
    status = 0
    times: dict[str, float] = {}
    try:
        for i, (share, speed) in enumerate(shares, 1):
            command = [godot, *speed, *GODOT_ARGS, "-rd", f"res://reports/shards/{i}", "-rc", "1"]
            for suite in share:
                command += ["-a", f"res://{suite}"]
            log = (OUT / f"gdunit-{i}.log").open("wb")
            logs.append(log)
            process = subprocess.Popen(command, cwd=GAME, env=shard_env(OUT / f"home-{i}"), stdout=log, stderr=subprocess.STDOUT)
            running.append((i, share, process))
        for i, share, process in running:
            code = process.wait()
            done = read_results(reports / str(i))
            times.update(done)
            missing = [s for s in share if s not in done]
            print(f"shard {i}: exit {code}, {len(share) - len(missing)} of {len(share)} suites, "
                  f"{sum(done.values()):.0f} s of tests (build/ci/gdunit-{i}.log)")
            for suite in missing:
                print(f"NO RESULT for {suite}: its process stopped early or skipped it")
            if missing or code not in (0, ORPHANS):
                status = 1
            elif code == ORPHANS and status == 0:
                status = ORPHANS
    finally:
        for _, _, process in running:  # still running only when a launch failed or we were stopped
            if process.poll() is None:
                process.terminate()
                process.wait()
        for log in logs:
            log.close()
    print(f"{len(times)} suites in {time.monotonic() - started:.0f} s with {len(shares)} processes")
    if args.save_times and status == 0:
        slow = {s: round(t, 1) for s, t in sorted(times.items()) if t >= SAVE_ABOVE_S}
        TIMES.write_text(json.dumps(slow, indent=2) + "\n")
        print(f"saved {len(slow)} suite times to {TIMES.relative_to(ROOT)}")
    return status


if __name__ == "__main__":
    sys.exit(main())
