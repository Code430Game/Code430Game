import json
import operator
import os
import re
import sys
from dataclasses import dataclass
from datetime import UTC, datetime
from pathlib import Path
from stat import S_IMODE
from tempfile import NamedTemporaryFile
from typing import Any

TASK = re.compile(r"^(?P<indent>[ \t]*)[-*] \[(?P<box>[ xX])\] (?P<text>.*)")
NOTE = re.compile(r"<!--\s*playlog:\s*(.*?)\s*-->[ \t]*(?:\r?\n)?$")
ORPHAN_NOTE = re.compile(r"^[ \t]*<!--\s*playlog:")
IDENTIFIER = re.compile(r"[A-Za-z0-9_][A-Za-z0-9_.:-]*")
CONDITION = re.compile(r"(?P<key>[\w.]+)(?P<op>==|!=|>=|<=|=|>|<)(?P<value>.+)")
COMPARISONS = {
    "=": operator.eq,
    "==": operator.eq,
    "!=": operator.ne,
    ">": operator.gt,
    "<": operator.lt,
    ">=": operator.ge,
    "<=": operator.le,
}
MISSING = object()


@dataclass(frozen=True)
class Session:
    header: dict[str, Any]
    records: list[dict[str, Any]]


@dataclass(frozen=True)
class Predicate:
    key: str
    comparison: str
    expected: str | bool | int | float

    def matches(self, session: Session, record: dict[str, Any]) -> bool:
        if self.key.startswith("session."):
            actual = session.header.get(self.key.removeprefix("session."), MISSING)
        elif self.key in ("x", "z", "time_ms"):
            actual = record.get(self.key, MISSING)
        else:
            actual = record["fields"].get(self.key, MISSING)
        if type(actual) in (int, float) and type(self.expected) in (int, float):
            return COMPARISONS[self.comparison](actual, self.expected)
        if type(actual) is type(self.expected) and self.comparison in ("=", "==", "!="):
            return COMPARISONS[self.comparison](actual, self.expected)
        return False


@dataclass(frozen=True)
class Match:
    kind: str
    predicates: list[Predicate]

    def matches(self, session: Session, record: dict[str, Any]) -> bool:
        return record["kind"] == self.kind and all(
            predicate.matches(session, record) for predicate in self.predicates
        )


@dataclass(frozen=True)
class Task:
    line_index: int
    note_index: int
    task: re.Match[str]
    conditions: list[Match]


def parse_expression(expression: str) -> list[Match]:
    """Parse comma-separated events with optional whitespace-separated field comparisons."""
    matches = []
    for term in expression.split(","):
        words = term.split()
        if not words or IDENTIFIER.fullmatch(words[0]) is None:
            raise ValueError(f"invalid event in {expression!r}")
        predicates = []
        for word in words[1:]:
            condition = CONDITION.fullmatch(word)
            if condition is None:
                raise ValueError(f"invalid field condition {word!r}")
            key, comparison, raw_value = condition.group("key", "op", "value")
            try:
                value = json.loads(raw_value)
            except json.JSONDecodeError:
                if IDENTIFIER.fullmatch(raw_value) is None:
                    raise ValueError(f"invalid field value {raw_value!r}") from None
                value = raw_value
            if type(value) not in (str, bool, int, float):
                raise ValueError(f"invalid field value {raw_value!r}")
            if comparison not in ("=", "==", "!=") and type(value) not in (int, float):
                raise ValueError(f"comparison {comparison!r} requires a number")
            predicates.append(Predicate(key, comparison, value))
        matches.append(Match(words[0], predicates))
    return matches


def read_sessions(logs: Path) -> list[Session]:
    """Read complete rows even when a running or interrupted game left a partial final row."""
    sessions = []
    for path in sorted(logs.glob("*.jsonl"), reverse=True):
        rows = []
        with path.open("rb") as source:
            for index, line in enumerate(source, 1):
                if not line.endswith(b"\n"):
                    break
                try:
                    row = json.loads(line)
                    if not isinstance(row, dict):
                        raise TypeError("expected an object")
                    rows.append(row)
                except (ValueError, TypeError) as error:
                    print(f"playlog: {path}:{index}: {error}", file=sys.stderr)
                    if index == 1:
                        break
        if not rows:
            continue
        header, *events = rows
        if (
            header.get("kind") != "session"
            or header.get("version") != 1
            or header.get("session") != path.stem
        ):
            print(f"playlog: {path}: invalid or unsupported session header", file=sys.stderr)
            continue
        records = [
            row
            for row in events
            if isinstance(row.get("kind"), str)
            and type(row.get("time_ms")) is int
            and row["time_ms"] >= 0
            and isinstance(row.get("fields"), dict)
        ]
        sessions.append(Session(header, records))
    return sessions


def annotated_tasks(lines: list[str], path: Path) -> list[Task]:
    """Find open checklist items with a playlog note on the same or next line."""
    tasks = []
    for index, line in enumerate(lines):
        task = TASK.match(line)
        if task is None or task["box"] != " ":
            continue
        note_index = index
        note = NOTE.search(line)
        if note is None and index + 1 < len(lines) and ORPHAN_NOTE.match(lines[index + 1]):
            note_index += 1
            note = NOTE.search(lines[note_index])
            if note is None:
                raise ValueError(f"{path}:{note_index + 1}: unclosed playlog note")
        if note is not None:
            try:
                conditions = parse_expression(note[1])
            except ValueError as error:
                raise ValueError(f"{path}:{note_index + 1}: {error}") from error
            tasks.append(Task(index, note_index, task, conditions))
    return tasks


def evidence_for(conditions: list[Match], sessions: list[Session]) -> str | None:
    """Use the newest session containing all required events, recording each matching time."""
    for session in sessions:
        evidence = []
        for condition in conditions:
            row = next((row for row in session.records if condition.matches(session, row)), None)
            if row is None:
                break
            seconds, milliseconds = divmod(row["time_ms"], 1000)
            minutes, seconds = divmod(seconds, 60)
            evidence.append(f"{condition.kind} at {minutes:02d}:{seconds:02d}.{milliseconds:03d}")
        else:
            return f"{session.header['session']} ({', '.join(evidence)})"
    return None


def check_tasks(changes: Path, sessions: list[Session], *, tick: bool = False) -> None:
    """Report annotated tasks in active changes and optionally record their evidence."""
    if not changes.is_dir():
        raise ValueError(f"changes directory does not exist: {changes}")
    updates = []
    for path in sorted(changes.glob("*/tasks.md")):
        if path.parent.name == "archive":
            continue
        with path.open(encoding="utf-8", newline="") as source:
            lines = source.readlines()
        notes = {}
        for item in annotated_tasks(lines, path):
            task = item.task
            label = NOTE.sub("", task["text"]).strip()
            evidence = evidence_for(item.conditions, sessions)
            if evidence is None:
                print(f"not seen  {path.parent.name} {label}")
                continue
            print(f"seen      {path.parent.name} {label} ({evidence})")
            if tick:
                note_index = item.note_index
                ending = "\r\n" if lines[note_index].endswith("\r\n") else "\n"
                if not lines[note_index].endswith("\n"):
                    lines[note_index] += ending
                box = task.start("box")
                line = lines[item.line_index]
                lines[item.line_index] = line[:box] + "x" + line[box + 1 :]
                notes[note_index] = (
                    f"{task['indent']}  - {datetime.now(UTC).date()} playlog: {evidence}{ending}"
                )
        if notes:
            updates.append((path, lines, notes))
    for path, lines, notes in updates:
        _write_tasks(path, lines, notes)


def _write_tasks(path: Path, lines: list[str], notes: dict[int, str]) -> None:
    with NamedTemporaryFile(
        mode="w", encoding="utf-8", newline="", dir=path.parent, delete=False
    ) as target:
        temporary = Path(target.name)
        try:
            for index, line in enumerate(lines):
                target.write(line)
                if index in notes:
                    target.write(notes[index])
            target.close()
            temporary.chmod(S_IMODE(path.stat().st_mode))
            os.replace(temporary, path)
        finally:
            temporary.unlink(missing_ok=True)
