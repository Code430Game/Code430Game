"""The area study (tools/issue_summary/study.py): key parsing, the split, scoring, requests."""

from __future__ import annotations

import json

import pytest

import issue_summary.summary as s
from issue_summary import study


def test_key_rows_reads_blank_and_filled_cells() -> None:
    text = (
        "| # | Filed | AI | Correct | Why |\n|---|---|---|---|---|\n"
        "| 170 | roads | | roads | ramp slab (#206) |\n"
        "| 250 | roads | other | police | can police see me |\n"
    )
    rows = study.key_rows(text)
    assert [r["issue"] for r in rows] == [170, 250]
    assert rows[0]["old_ai"] is None and rows[1]["old_ai"] == "other"
    assert rows[1]["correct"] == "police"


def test_the_real_key_parses_every_row() -> None:
    rows = study.key_rows(study.KEY.read_text())
    assert len(rows) >= 50
    assert all(r["correct"] in study.NEW_AREAS for r in rows)


def test_halves_split_the_key_without_overlap() -> None:
    rows = [{"issue": n} for n in range(10, 20)]
    tune, test = study.half(rows, "tune"), study.half(rows, "test")
    assert len(tune) == len(test) == 5
    assert not {r["issue"] for r in tune} & {r["issue"] for r in test}
    assert study.half(rows, "all") == rows


def _row(area: str, correct: str, conf: float) -> dict:
    return {
        "issue": 1,
        "filed": "roads",
        "correct": correct,
        "area": area,
        "confidence": conf,
        "has_play_log": False,
        "why": "",
    }


def test_score_puts_confidence_on_band_boundaries() -> None:
    card = study.score(
        [_row("roads", "roads", 0.85), _row("roads", "police", 0.84), _row("roads", "roads", 1.0)]
    )
    assert "0.85-0.95: 1/1 (100%)" in card
    assert "0.70-0.85: 0/1 (0%)" in card
    assert "0.95-1.00: 1/1 (100%)" in card
    assert "model right: 2/3" in card


def test_the_new_list_and_confidence_are_asked_for() -> None:
    assert "police" in study.SCHEMA["properties"]["suggested_area"]["enum"]
    assert "confidence" in study.SCHEMA["required"]
    assert "police = officers" in study.INSTRUCTIONS
    assert "other = police, gangs" not in study.INSTRUCTIONS
    assert study.SCHEMA is s.SCHEMA  # the study asks what production asks


def test_a_failing_model_call_puts_the_summary_schema_back(monkeypatch: pytest.MonkeyPatch) -> None:
    original = s.SCHEMA
    monkeypatch.setattr(s, "gh", lambda *a: '{"body": ""}')
    monkeypatch.setattr(s, "screenshot_of", lambda *a: None)

    def boom(*a, **k):
        assert s.SCHEMA is study.SCHEMA
        raise RuntimeError("down")

    monkeypatch.setattr(s, "summarise", boom)
    with pytest.raises(RuntimeError):
        study.ask_one("o/r", 1, {})
    assert s.SCHEMA is original


def test_state_is_read_from_the_diagnostics(monkeypatch: pytest.MonkeyPatch) -> None:
    body = '<!-- code430-report {"description": "x", "diagnostics": {"state": {"wanted_stars": 1}}} -->'
    monkeypatch.setattr(s, "gh", lambda *a: json.dumps({"body": body}))
    monkeypatch.setattr(s, "screenshot_of", lambda *a: None)
    monkeypatch.setattr(
        s, "summarise", lambda *a, **k: ({"suggested_area": "police", "confidence": 0.9}, "m", "")
    )
    row = study.ask_one("o/r", 1, {})
    assert row["has_state"] and row["area"] == "police" and row["confidence"] == 0.9


def test_jev_asks_one_choice_over_the_areas_and_sends_the_image_as_an_asset() -> None:
    body, headers = study.jev_request(
        {"description": "x", "id": "20261211T1-abcdef12"}, [], b"\xff\xd8\xffjpg"
    )
    q = body["questions"]["area"]
    assert q["type"] == "choice" and set(q["criteria"]) == set(study.NEW_AREAS)
    ref = body["state"]["screenshot"]
    assert body["assets"][ref]["format"] == "jpg" and headers == {
        "TypeSafe-Danger-Zone-Images": "true"
    }
    body, headers = study.jev_request({"description": "x"}, [], None)
    assert "assets" not in body and headers == {}


def test_jev_needs_allow_paid() -> None:
    with pytest.raises(SystemExit):
        study.main(["--repo", "o/r", "--backend", "jev", "--only", "273"])
