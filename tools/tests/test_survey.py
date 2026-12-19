from survey.spots import diff, merge, rank, summary_md


def hit(t, x, z, v=0.2, name="Bank Street"):
    return {
        "type": t,
        "x": x,
        "y": 70.0,
        "z": z,
        "value": v,
        "name": name,
        "line": "road",
        "struck": "roads",
        "pass": "geometry",
    }


def test_hits_within_five_metres_of_one_type_are_one_spot():
    spots = merge(
        [hit("step", 0, 0, 0.2), hit("step", 3, 0, 0.4), hit("step", 20, 0), hit("hole", 1, 0)]
    )
    steps = [s for s in spots if s["type"] == "step"]
    assert len(steps) == 2
    near = next(s for s in steps if s["count"] == 2)
    assert near["value"] == 0.4 and near["x"] == 3.0  # the worst hit places the spot


def test_holes_rank_above_steps_and_bigger_values_first():
    spots = rank(
        merge([hit("step", 0, 0, 0.9), hit("hole", 100, 0, 1.0), hit("step", 200, 0, 0.2)])
    )
    assert [s["type"] for s in spots] == ["hole", "step", "step"]
    assert spots[1]["value"] == 0.9


def test_a_spot_two_passes_found_ranks_first_in_its_type():
    a = hit("damage", 0, 0, 5.0)
    b = dict(hit("damage", 1, 0, 1.0), **{"pass": "drive"})
    c = hit("damage", 50, 0, 9.0)
    spots = merge([a, b, c])
    assert spots[0]["passes"] == ["drive", "geometry"]


def test_diff_finds_new_and_gone_spots():
    old = merge([hit("step", 0, 0), hit("hole", 50, 0)])
    new = merge([hit("step", 2, 0), hit("ledge", 80, 0)])
    added, gone = diff(old, new)
    assert [s["type"] for s in added] == ["ledge"]
    assert [s["type"] for s in gone] == ["hole"]


def test_the_summary_is_a_short_table():
    md = summary_md("test", merge([hit("hole", 0, 0), hit("step", 10, 0)]))
    assert "| 1 | hole | Bank Street |" in md
    assert "hole 1, step 1" in md


def test_a_chain_of_hits_is_one_spot():
    spots = merge([hit("step", 0, 0, 3.0), hit("step", 4, 0, 2.5), hit("step", 8, 0, 2.0)])
    assert len(spots) == 1
    assert spots[0]["count"] == 3 and spots[0]["x"] == 0.0


def test_a_run_with_no_hit_files_fails(tmp_path, capsys):
    from survey.__main__ import main

    assert main([str(tmp_path)]) == 1
    (tmp_path / "hits-geometry.jsonl").write_text("")
    assert main([str(tmp_path)]) == 0
