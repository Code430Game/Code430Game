"""Story pack checks (add-story-pack 1.1, 1.1a): mission and stories schemas, the cross checks
and positions on the map the story is placed on."""

import json
from pathlib import Path

from pack_tools.validate import REPO_ROOT, validate_root

BONE = REPO_ROOT / "packs" / "code430-story-the-bone"

MAP = {
    "schema_version": 0,
    "id": "test.map",
    "name": "Map",
    "version": "1.0.0",
    "type": "map",
    "engine_api": 0,
    "license": "ODbL-1.0",
    "attribution": ["© OpenStreetMap contributors"],
    "map": {
        "bbox": [45.41, -75.71, 45.43, -75.68],
        "origin": {"lat": 45.42, "lon": -75.695, "easting": 0.0, "northing": 0.0},
        "crs": "EPSG:32618",
    },
}


def mission(**over) -> dict:
    m = {
        "id": "m1",
        "descriptors": {},
        "giver": {"x": 0, "z": 0},
        "objectives": [
            {"id": "a", "type": "go_to", "x": 100, "z": 50, "radius_m": 10},
            {"id": "b", "type": "deliver", "x": 0, "z": 0, "radius_m": 4},
        ],
        "variants": {"fallback": {"title": "M1", "objectives": {"a": "Go", "b": "Back"}}},
    }
    m.update(over)
    return m


def story_pack(
    root: Path, missions: list[dict], stories: list[dict], extra: dict | None = None
) -> Path:
    manifest = {
        "schema_version": 1,
        "id": "test.story",
        "name": "Story",
        "version": "1.0.0",
        "type": "story",
        "engine_api": 0,
        "license": "CC-BY-SA-4.0",
        "attribution": ["Story by tests"],
        "dependencies": [{"id": "test.map", "version": "^1.0.0"}],
        "supported_modes": ["gritty"],
        "max_descriptors": {"violence": "strong", "crime": "strong"},
        "story": {"map": "test.map"},
        "content": [
            {"type": "missions", "path": "missions.v1.json"},
            {"type": "stories", "path": "stories.v1.json"},
        ],
    }
    pack = root / "story"
    pack.mkdir(parents=True)
    (pack / "pack.json").write_text(json.dumps(manifest))
    (pack / "missions.v1.json").write_text(json.dumps({"schema_version": 1, "missions": missions}))
    (pack / "stories.v1.json").write_text(json.dumps({"schema_version": 1, "stories": stories}))
    for rel, data in (extra or {}).items():
        (pack / rel).write_text(json.dumps(data))
    m = root / "map"
    m.mkdir()
    (m / "pack.json").write_text(json.dumps(MAP))
    return pack


def story(sid="s1", kind="main", missions=("m1",), requires=None) -> dict:
    st = {
        "id": sid,
        "kind": kind,
        "missions": list(missions),
        "variants": {"fallback": {"title": sid}},
    }
    if requires is not None:
        st["gates"] = {"requires": list(requires)}
    return st


def story_errors(root: Path) -> list[str]:
    reports = {r.manifest.get("id"): r for r in validate_root(root)}
    return reports["test.story"].errors


def test_the_bone_is_valid() -> None:
    reports = validate_root(BONE)
    assert reports[0].errors == []


def test_a_good_story_pack_passes(tmp_path: Path) -> None:
    story_pack(tmp_path, [mission()], [story()])
    assert story_errors(tmp_path) == []


def test_unknown_step_type_fails(tmp_path: Path) -> None:
    m = mission()
    m["objectives"][0]["type"] = "teleport"
    story_pack(tmp_path, [m], [story()])
    errors = story_errors(tmp_path)
    assert any("missions.v1.json" in e for e in errors), errors


def test_position_off_the_map_fails(tmp_path: Path) -> None:
    m = mission()
    m["objectives"][0]["x"] = 9000
    story_pack(tmp_path, [m], [story()])
    errors = story_errors(tmp_path)
    assert any("objective 'a'" in e and "outside the map 'test.map'" in e for e in errors), errors


def test_gate_cycle_names_both_stories(tmp_path: Path) -> None:
    missions = [mission(), mission(id="m2")]
    stories = [story("a", "main", ["m1"], ["b"]), story("b", "side", ["m2"], ["a"])]
    story_pack(tmp_path, missions, stories)
    errors = story_errors(tmp_path)
    cycle = [e for e in errors if "gate cycle" in e]
    assert len(cycle) == 1 and "a" in cycle[0] and "b" in cycle[0], errors


def test_gate_on_a_mission_in_another_story_counts_for_cycles(tmp_path: Path) -> None:
    missions = [mission(), mission(id="m2")]
    stories = [story("a", "main", ["m1"], ["m2"]), story("b", "side", ["m2"], ["m1"])]
    story_pack(tmp_path, missions, stories)
    assert any("gate cycle" in e for e in story_errors(tmp_path))


def test_unknown_gate_and_mission_ids_fail(tmp_path: Path) -> None:
    story_pack(tmp_path, [mission()], [story(missions=["m1", "nope"], requires=["ghost"])])
    errors = story_errors(tmp_path)
    assert any("unknown mission 'nope'" in e for e in errors), errors
    assert any("unknown id 'ghost'" in e for e in errors), errors


def test_one_main_story_and_one_story_per_mission(tmp_path: Path) -> None:
    story_pack(tmp_path, [mission()], [story("a"), story("b")])
    errors = story_errors(tmp_path)
    assert any("more than one main story" in e for e in errors), errors
    assert any("mission 'm1' is in both" in e for e in errors), errors


def test_objective_texts_and_guards_must_match(tmp_path: Path) -> None:
    m = mission()
    m["variants"]["fallback"]["objectives"]["zzz"] = "?"
    m["objectives"].insert(
        1, {"id": "g", "type": "grab", "x": 100, "z": 50, "radius_m": 2, "guarded_by": "nobody"}
    )
    story_pack(tmp_path, [m], [story()])
    errors = story_errors(tmp_path)
    assert any("unknown objective 'zzz'" in e for e in errors), errors
    assert any("unknown faction 'nobody'" in e for e in errors), errors


def test_a_base_faction_can_guard(tmp_path: Path) -> None:
    m = mission()
    m["objectives"].insert(
        1,
        {"id": "g", "type": "grab", "x": 100, "z": 50, "radius_m": 2, "guarded_by": "double-cross"},
    )
    story_pack(tmp_path, [m], [story()])
    assert story_errors(tmp_path) == []


def test_turf_corners_must_be_on_the_map(tmp_path: Path) -> None:
    turf = {
        "schema_version": 0,
        "turfs": [
            {
                "id": "t",
                "name": "T",
                "faction": "double-cross",
                "ring": [[0, 0], [10, 0], [10, 9000], [0, 10]],
                "centre": [5, 5],
            }
        ],
    }
    pack = story_pack(tmp_path, [mission()], [story()], {"turf.v0.json": turf})
    manifest = json.loads((pack / "pack.json").read_text())
    manifest["content"].append({"type": "turf", "path": "turf.v0.json"})
    (pack / "pack.json").write_text(json.dumps(manifest))
    assert any("turf: t: ring point 2" in e for e in story_errors(tmp_path))
