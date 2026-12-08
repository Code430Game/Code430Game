"""Turns a validated report into a GitHub issue: title, labels and a Markdown body.

Everything a player typed and everything the game measured is untrusted here. Text is defused
before it reaches Markdown: HTML is escaped, @mentions are broken with a zero-width space so
nobody is pinged, and links are shown as code so they cannot be dressed up. The body stays
under GitHub's 65,536-character limit by dropping the oldest log lines first.
"""

from __future__ import annotations

import json
import re

BODY_LIMIT = 65_000  # GitHub allows 65,536; leave room for the trailing comment's escaping
ZWSP = "\u200b"
AREAS = {
    "roads": "Roads and junctions",
    "traffic": "Traffic",
    "pedestrians": "Pedestrians",
    "vehicles": "Vehicles and handling",
    "world": "Buildings and world",
    "visuals": "Visuals",
    "performance": "Performance",
    "controls": "Controls and menus",
    "audio": "Audio",
    "crash": "Crash or freeze",
    "other": "Other",
}
SEVERITIES = {
    "cosmetic": "Cosmetic",
    "annoying": "Annoying",
    "blocks_play": "Blocks play",
    "crash": "Crash",
}
_URL = re.compile(r"https?://[^\s<>`]+")
_CONTROL = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]")


def defuse(text: str) -> str:
    """Untrusted text made safe for Markdown: no HTML, no mentions, links shown as code."""
    text = _CONTROL.sub("", text)
    text = text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
    text = text.replace("@", "@" + ZWSP)
    return _URL.sub(lambda m: "`" + m.group(0) + "`", text)


def defuse_title(text: str) -> str:
    """Titles are plain text on GitHub; only control characters and mentions matter."""
    return _CONTROL.sub("", text).replace("@", "@" + ZWSP).strip()


def labels(report: dict) -> list[str]:
    return (
        [
            "in-game-report",
            "needs-triage",
            f"area:{report['area']}",
            f"severity:{report['severity']}",
        ]
        + [f"tag:{t}" for t in report.get("tags", [])]
        + (
            # The public reporter hash (privacy.public), so one tester's reports filter together.
            [f"reporter:{report['reporter_id']}"] if report.get("reporter_id") else []
        )
    )


def tag_name(tag_id: str) -> str:
    """A tag id as words, fell_through as Fell through (the game's own labels follow this rule)."""
    words = tag_id.replace("_", " ").strip()
    return words[:1].upper() + words[1:]


def marker(report_id: str) -> str:
    """The line that identifies a report's issue; the relay searches for it before filing."""
    return f"<!-- code430-report-id {report_id} -->"


def _code(value: str) -> str:
    """Inline code for an id from the report; backticks would end the span, so they go."""
    return "`" + _CONTROL.sub("", value).replace("`", "").replace("\n", " ") + "`"


def _cell(value: object) -> str:
    return defuse(str(value)).replace("|", "\\|").replace("\n", " ")


def _n(value: object) -> object:
    """8.0 as 8: the game reloads saved reports, and Godot reads every JSON number as a float."""
    return int(value) if isinstance(value, float) and value.is_integer() else value


def _os_name(m: dict) -> str:
    """'SteamOS (Linux)', or just 'macOS' when the distribution is the OS's own name."""
    if m["distribution"] in ("", m["os"]):
        return m["os"]
    return f"{m['distribution']} ({m['os']})"


def _state(st: dict) -> str:
    """The player's state as one line: stars, seen, speed and vehicle, health, level."""
    bits = [f"{st['wanted_stars']}★" + (", seen" if st["seen"] else ", unseen")]
    bits.append(f"{_n(st['speed_kph'])} km/h " + (st["vehicle"] or "on foot"))
    bits.append(f"health {_n(st['health'])}")
    if st["above_ground_m"] is not None:
        bits.append(f"{st['above_ground_m']:+} m above ground")
    if st["road_level"]:
        bits.append(f"road: {st['road_level']}")
    if st["garage"]:
        bits.append(f"garage {st['garage']}")
    return ", ".join(bits)


def _table(report: dict) -> list[str]:
    d = report["diagnostics"]
    b, m, s, place, ft = d["build"], d["machine"], d["settings"], d["place"], d["frame_time"]
    build_bits = [b["branch"], b["date"], "dirty" if b["dirty"] else "", b["source"]]
    packs = ", ".join(f"{p['id']} {p['version']}" for p in d["packs"]) or "none"
    session = d["session"]
    rows = [
        ("Build", f"{b['commit']} ({', '.join(x for x in build_bits if x)})"),
        ("Godot", d["engine"]["godot"]),
        (
            "Machine",
            f"{_os_name(m)} {m['os_version']}, {m['cpu']} ×{_n(m['cpu_count'])}, "
            f"{m['gpu']} ({m['graphics_api']}), {_n(m['memory_mb'])} MB"
            + (", Steam Deck" if m["deck"] else ""),
        ),
        (
            "Settings",
            (
                f"preset {s['preset']}, tone {s['tone_mode']}, "
                f"{_n(m['resolution'][0])}×{_n(m['resolution'][1])}"
            ),
        ),
        ("Packs", packs),
        (
            "Session",
            session["role"]
            if session["role"] == "single"
            else f"{session['role']}, {_n(session['peers'])} players",
        ),
        (
            "Place",
            (
                f"x {place['x']}, y {place['y']}, z {place['z']}, "
                f"heading {place['heading_deg']}°, {place['mode']}, {place['time_of_day']}"
            ),
        ),
        ("Frame time", f"avg {ft['avg_ms']} ms, p99 {ft['p99_ms']} ms over {ft['seconds']} s"),
    ]
    if "state" in d:
        rows.insert(-1, ("State", _state(d["state"])))
    return ["| | |", "|---|---|"] + [f"| {k} | {_cell(v)} |" for k, v in rows]


def _comment_json(report: dict) -> str:
    slim = {k: v for k, v in report.items() if k not in {"log_tail", "play_log"}}
    # "--" may not appear inside an HTML comment; \u002d is the same character to a JSON reader.
    return json.dumps(slim, separators=(",", ":"), sort_keys=True).replace("--", "-\\u002d")


def body(report: dict, screenshot_url: str | None, play_log: list[dict] | None = None) -> str:
    """The issue body. Trims the oldest diagnostic lines first to make room for the play log."""
    place = report["diagnostics"]["place"]
    where = f"x {place['x']}, z {place['z']}"
    ids = ", ".join(
        x
        for x in (
            place["road"] and defuse(place["road"]),
            place["edge_id"] and f"edge {_code(place['edge_id'])}",
            place["node_id"] and f"junction {_code(place['node_id'])}",
        )
        if x
    )
    head = [
        f"**Area:** {AREAS[report['area']]} · **Severity:** {SEVERITIES[report['severity']]} · "
        f"**Place:** {where}" + (f" ({ids})" if ids else ""),
        "",
    ]
    if report.get("tags"):
        head[1:1] = ["", "**Tags:** " + ", ".join(defuse(tag_name(t)) for t in report["tags"])]
    if report["description"].strip():
        head += [defuse(report["description"]), ""]
    if screenshot_url:
        head += [f"![screenshot]({screenshot_url})", ""]
    if report["reporter_id"]:
        head += [
            (
                f"Reporter `{report['reporter_id']}` (included by the player: a one-way hash of a"
                " random id made on their install, the same on each of its reports)."
            ),
            "",
        ]
    head += ["<details><summary>Diagnostics</summary>", ""] + _table(report) + [""]
    tail = [
        marker(report["id"]),
        f"<!-- code430-report {_comment_json(report)} -->",
    ]
    log = [line.replace("~~~", "~ ~ ~") for line in report["log_tail"]]
    play_lines = [json.dumps(row) for row in play_log] if play_log else []
    while True:
        log_block = ["~~~text", *log, "~~~", ""] if log else []
        play_block = (
            [
                "<details><summary>Play log</summary>",
                "",
                "~~~json",
                *play_lines,
                "~~~",
                "",
                "</details>",
                "",
            ]
            if play_lines
            else []
        )
        text = "\n".join(head + log_block + ["</details>", ""] + play_block + tail)
        if len(text) <= BODY_LIMIT or not (log or play_lines):
            return text
        if log:
            log = log[max(1, len(log) // 10) :]
        else:
            play_lines = play_lines[max(1, len(play_lines) // 10) :]


def title(report: dict) -> str:
    return defuse_title(report["title"])[:120] or AREAS[report["area"]]
