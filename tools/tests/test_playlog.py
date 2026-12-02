import json
import os
import shutil
import subprocess
import sys
from datetime import UTC, datetime
from pathlib import Path

import pytest

from playlog.check import annotated_tasks, check_tasks, parse_expression, read_sessions

ROOT = Path(__file__).resolve().parents[2]
FIXTURE = Path(__file__).parent / "fixtures/playlog"
TASKS = Path("playlog-fixture/tasks.md")
FIRST = "20261021T170000-000-0000000000000001"


def test_checks_report_historical_evidence_and_ignore_a_truncated_tail(capsys):
    original = (FIXTURE / "changes" / TASKS).read_bytes()
    sessions = read_sessions(FIXTURE / "logs")
    check_tasks(FIXTURE / "changes", sessions)
    output = capsys.readouterr().out
    assert f"{FIRST} (ambulance_arrived at 00:13.000)" in output
    assert f"{FIRST} (weather_changed at 01:21.000)" in output
    assert f"{FIRST} (garage_entered at 01:32.765, tester_hour_picked at 00:21.000)" in output
    assert "not seen  playlog-fixture 4.4" in output
    assert "not seen  playlog-fixture 4.5" in output
    assert "4.6" not in output
    assert "4.7" not in output
    assert (FIXTURE / "changes" / TASKS).read_bytes() == original


def test_tick_only_updates_seen_active_tasks_and_preserves_notes(tmp_path, capsys):
    changes = shutil.copytree(FIXTURE / "changes", tmp_path / "changes")
    archived = changes / "archive/2026-10-20-example"
    archived.mkdir(parents=True)
    old = archived / "tasks.md"
    old.write_text("- [ ] 1.1 Archived. <!-- playlog: ambulance_arrived -->\n")

    sessions = read_sessions(FIXTURE / "logs")
    check_tasks(changes, sessions, tick=True)
    text = (changes / TASKS).read_text()
    for task in ("4.1", "4.2", "4.3", "4.7"):
        assert f"- [x] {task}" in text
    for task in ("4.4", "4.5", "4.6"):
        assert f"- [ ] {task}" in text
    assert (
        f"  - {datetime.now(UTC).date()} playlog: {FIRST} (ambulance_arrived at 00:13.000)" in text
    )
    assert "    \n" not in text
    assert text.count(f"  - {datetime.now(UTC).date()} playlog:") == 3
    assert "2026-10-20 human checked it." in text
    assert "- [ ] 1.1 Archived." in old.read_text()
    capsys.readouterr()
    check_tasks(changes, sessions, tick=True)
    assert "seen      " not in capsys.readouterr().out
    assert (changes / TASKS).read_text() == text


@pytest.mark.parametrize("expression", ["", "sample,", "sample x>=north", "sample driving"])
def test_invalid_expressions_have_clear_errors(expression):
    with pytest.raises(ValueError, match="invalid|requires a number"):
        parse_expression(expression)


def test_repo_annotations_reference_real_fields():
    schema = json.loads((ROOT / "game/core/playlog/events.json").read_text())
    changes = ROOT / "openspec/changes"
    for path in changes.glob("*/tasks.md"):
        for task in annotated_tasks(path.read_text().splitlines(), path):
            for match in task.conditions:
                fields = schema[match.kind]["fields"]
                assert all(
                    p.key in fields or p.key in {"x", "z", "time_ms", "session.tone"}
                    for p in match.predicates
                )


@pytest.fixture
def deck_checkout(tmp_path):
    scripts = tmp_path / "scripts"
    scripts.mkdir()
    script = scripts / "deck-playlog.sh"
    shutil.copy2(ROOT / "scripts/deck-playlog.sh", script)
    ssh = tmp_path / "fake-ssh"
    ssh.write_text(
        """#!/usr/bin/env bash
set -e
printf '%s\\n' "$@" > "$PLAYLOG_SSH_ARGUMENTS"
if [ "${PLAYLOG_SSH_FAIL:-0}" -ne 0 ]; then exit 1; fi
bash -c "${@: -1}"
"""
    )
    uv = tmp_path / "uv"
    uv.write_text(
        """#!/usr/bin/env bash
set -e
while [ "$1" != python ]; do shift; done
shift
exec "$PLAYLOG_PYTHON" "$@"
"""
    )
    ssh.chmod(0o755)
    uv.chmod(0o755)
    remote = tmp_path / "remote/godot/app_userdata/Code 430/playlog"
    shutil.copytree(FIXTURE / "logs", remote)
    shutil.copytree(FIXTURE / "changes", tmp_path / "openspec/changes")
    env = os.environ | {
        "DECK_HOST": "env-deck.local",
        "DECK_SSH": str(ssh),
        "PATH": f"{tmp_path}{os.pathsep}{os.environ['PATH']}",
        "PLAYLOG_PYTHON": sys.executable,
        "PLAYLOG_SSH_ARGUMENTS": str(tmp_path / "ssh-arguments"),
        "PYTHONPATH": str(ROOT / "tools"),
        "XDG_DATA_HOME": str(tmp_path / "remote"),
    }
    return script, env


def test_deck_dry_run_resolves_host_and_makes_no_changes(deck_checkout, tmp_path):
    script, env = deck_checkout
    run = subprocess.run([script, "--dry-run"], env=env, text=True, capture_output=True, check=True)
    assert "deck@env-deck.local" in run.stdout
    assert "python -m playlog check" in run.stdout
    assert not (tmp_path / "ssh-arguments").exists()
    assert not (tmp_path / "build").exists()


def test_deck_transfer_and_check_with_fake_ssh(deck_checkout, tmp_path):
    script, env = deck_checkout
    command = [script, "tester@explicit.local", "--tick"]
    run = subprocess.run(command, env=env, text=True, capture_output=True, check=True)
    assert f"{FIRST} (ambulance_arrived at 00:13.000)" in run.stdout
    assert "tester@explicit.local" in (tmp_path / "ssh-arguments").read_text()
    logs = tmp_path / "build/playlog"
    assert sorted(p.name for p in logs.iterdir()) == sorted(
        p.name for p in (FIXTURE / "logs").iterdir()
    )
    assert "- [x] 4.1" in (tmp_path / "openspec/changes" / TASKS).read_text()

    failed = subprocess.run(
        command, env=env | {"PLAYLOG_SSH_FAIL": "1"}, capture_output=True, check=False
    )
    assert failed.returncode == 1
    assert b"could not copy logs" in failed.stderr
    assert len(list(logs.iterdir())) == 2
