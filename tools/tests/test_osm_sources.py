"""Every Overpass layer in a pack records where it came from (AGENTS.md, map data)."""

import json
from pathlib import Path

import pytest

from osm_import import __main__ as importer
from osm_import.__main__ import main
from osm_import.bridges import bridges_query
from osm_import.buildings import buildings_query
from osm_import.entrances import entrances_query
from osm_import.fetch import _cache_paths, overpass_query
from osm_import.osm_data import BBox
from osm_import.parking import parking_query
from osm_import.services import services_query
from osm_import.storefronts import storefronts_query
from osm_import.vegetation import vegetation_query
from osm_import.water import water_query
from tests.osm_helpers import BASE_LAT, BASE_LON, make_data
from tests.test_osm_houses import _house

LAYERS = [
    "roads",
    "water",
    "buildings",
    "bridges",
    "parking",
    "vegetation",
    "services",
    "storefronts",
    "entrances",
]


def _cache(cache: Path, bbox: BBox) -> None:
    """A download cache holding every query the import makes, so it runs offline."""
    roads = make_data([(1, [(-60.0, 0.0), (60.0, 0.0)], {"highway": "residential"})])
    queries = [
        overpass_query(bbox),
        water_query(bbox),
        buildings_query(bbox),
        bridges_query(bbox),
        parking_query(bbox),
        vegetation_query(bbox),
        services_query(bbox),
        storefronts_query(bbox),
        entrances_query(bbox),
    ]
    cache.mkdir()
    for n, (layer, query) in enumerate(zip(LAYERS, queries, strict=True)):
        data_path, meta_path = _cache_paths(cache, query)
        payload = roads.to_overpass_json() if layer == "roads" else {"elements": []}
        data_path.write_text(json.dumps(payload), encoding="utf-8")
        meta = {
            "kind": "overpass",
            "url": "https://overpass.example/api/interpreter",
            "query": query,
            "bbox": bbox.as_list(),
            "fetched_at": f"2026-10-0{n + 1}T00:00:00+00:00",
            "license": "ODbL-1.0",
            "attribution": "© OpenStreetMap contributors",
        }
        meta_path.write_text(json.dumps(meta), encoding="utf-8")


def test_each_layer_records_its_source_url_and_time(tmp_path: Path):
    """Review fix: only the roads query was recorded; water, buildings, bridges, parking,
    vegetation and services dropped theirs, though each is its own snapshot of the map."""
    bbox = BBox(BASE_LAT - 0.001, BASE_LON - 0.0015, BASE_LAT + 0.001, BASE_LON + 0.0015)
    _cache(tmp_path / "cache", bbox)
    pack = tmp_path / "pack"
    argv = [
        "import",
        "--bbox",
        ",".join(str(v) for v in bbox.as_list()),
        "--pack-out",
        str(pack),
        "--pack-id",
        "test.sources",
        "--dem",
        "flat",
        "--cache-dir",
        str(tmp_path / "cache"),
    ]
    assert main(argv) == 0
    meta = json.loads((pack / "road_graph.v0.json").read_text(encoding="utf-8"))["meta"]
    assert [s["layer"] for s in meta["sources"]] == LAYERS
    for n, s in enumerate(meta["sources"]):
        assert s["url"] == "https://overpass.example/api/interpreter"
        assert s["fetched_at"] == f"2026-10-0{n + 1}T00:00:00+00:00"


@pytest.fixture
def previous_export(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> tuple[Path, Path, list[str]]:
    bbox = BBox(BASE_LAT - 0.001, BASE_LON - 0.0015, BASE_LAT + 0.001, BASE_LON + 0.0015)
    _cache(tmp_path / "cache", bbox)
    monkeypatch.setattr(importer, "REPO_ROOT", tmp_path)
    previous = tmp_path / "packs" / "district"
    previous.mkdir(parents=True)
    (previous / "pack.json").write_text(
        json.dumps(
            {
                "schema_version": 1,
                "id": "test.district",
                "content": [{"type": "ads", "path": "content/more-ads.json"}],
                "supported_modes": ["gritty"],
                "max_descriptors": {},
            }
        ),
        encoding="utf-8",
    )
    (previous / "ads.v0.json").write_text('{"ads": []}', encoding="utf-8")
    (previous / "content").mkdir()
    (previous / "content" / "more-ads.json").write_text('{"ads": []}', encoding="utf-8")
    (previous / "overrides.json").write_text('{"turf": [{"id": "home"}]}', encoding="utf-8")
    (previous / "road_graph.v0.json").write_text("old graph", encoding="utf-8")
    out = tmp_path / "staged" / "fresh"
    return (
        previous,
        out,
        [
            "--bbox",
            ",".join(str(v) for v in bbox.as_list()),
            "--pack-out",
            str(out),
            "--pack-id",
            "test.district",
            "--dem",
            "flat",
            "--cache-dir",
            str(tmp_path / "cache"),
        ],
    )


def test_export_applies_building_overrides_from_the_previous_pack(previous_export):
    previous, out, argv = previous_export
    building_file = previous.parent / "buildings.osm.json"
    building_file.write_text(
        json.dumps(
            {
                "elements": [
                    _house(20, -5, 40, 5, 52, building="commercial"),
                ]
            }
        ),
        encoding="utf-8",
    )
    (previous / "overrides.json").write_text(
        json.dumps(
            {
                "building_entrances": {"w20.0": {"edge": 1, "offset_m": 3.5}},
                "building_facades": {"w20.0": {"style": "stone_heritage", "colour": "#bbccee"}},
            }
        ),
        encoding="utf-8",
    )
    assert main([*argv, "--buildings", "--buildings-json", str(building_file)]) == 0
    [building] = json.loads((out / "buildings.v0.json").read_text())["buildings"]
    assert building["entrance"]["source"] == "override"
    assert building["entrance"]["edge"] == 1
    assert building["reserved"] == [[1, 2.9, 4.1, "entrance"]]
    facade = building["facade"]
    assert (facade["style"], facade["source"], facade["colour"]) == (
        "stone_heritage",
        "override",
        "#bbccee",
    )


@pytest.mark.parametrize("explicit", [False, True])
def test_export_carries_authored_files(
    previous_export: tuple[Path, Path, list[str]],
    capsys: pytest.CaptureFixture[str],
    explicit: bool,
):
    previous, out, argv = previous_export
    if explicit:
        moved = previous.rename(previous.parent / "another-folder")
        previous = moved
        argv += ["--previous", str(moved)]
    assert main(argv) == 0
    output = capsys.readouterr().out
    for rel in ("ads.v0.json", "content/more-ads.json", "overrides.json"):
        assert (out / rel).read_bytes() == (previous / rel).read_bytes()
        assert f"carried over {out / rel}" in output
    assert (out / "road_graph.v0.json").read_bytes() != (
        previous / "road_graph.v0.json"
    ).read_bytes()
    assert json.loads((out / "turf.v0.json").read_text())["turfs"] == [{"id": "home"}]
    manifest = json.loads((out / "pack.json").read_text())
    assert manifest["schema_version"] == 1
    assert manifest["content"] == [{"type": "ads", "path": "content/more-ads.json"}]


@pytest.mark.parametrize("raceway", [False, True])
@pytest.mark.parametrize("in_place", [False, True])
def test_a_tracks_old_files_go_when_the_export_has_no_track(
    previous_export: tuple[Path, Path, list[str]], raceway: bool, in_place: bool
):
    """A lap file on a map with no raceway was written by hand, and stays."""
    previous, out, argv = previous_export
    graph = {"edges": [{"class": "raceway" if raceway else "residential"}]}
    (previous / "road_graph.v0.json").write_text(json.dumps(graph), encoding="utf-8")
    (previous / "lap.v0.json").write_text('{"schema_version": 0, "laps": []}', encoding="utf-8")
    (previous / "showroom.v0.json").write_text('{"lots": ["w1.0"]}', encoding="utf-8")
    argv.append("--new-origin")
    if in_place:
        argv[argv.index(str(out))] = str(previous)
        out = previous
    assert main(argv) == 0
    assert not (out / "showroom.v0.json").exists()
    assert (out / "lap.v0.json").exists() is not raceway


@pytest.mark.parametrize(
    ("asked", "region_dem", "used"),
    [
        (["--dem", "hrdem"], "hrdem-1m", "hrdem"),
        ([], "hrdem-1m", "hrdem-1m"),
        ([], None, "hrdem"),
    ],
)
def test_an_asked_for_elevation_source_wins_over_the_regions(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, asked, region_dem, used
):
    class Asked(Exception):
        pass

    def source(*_args, kind, **_kw):
        raise Asked(kind)

    monkeypatch.setattr(importer, "hrdem_source", source)
    bbox = BBox(BASE_LAT - 0.001, BASE_LON - 0.0015, BASE_LAT + 0.001, BASE_LON + 0.0015)
    _cache(tmp_path / "cache", bbox)
    region = {"bbox": bbox.as_list(), "pack_id": "test.dem", "pack_name": "Dem"}
    if region_dem:
        region["dem"] = region_dem
    path = tmp_path / "region.json"
    path.write_text(json.dumps(region), encoding="utf-8")
    argv = ["import", "--region", str(path), "--pack-out", str(tmp_path / "pack")]
    with pytest.raises(Asked, match=f"^{used}$"):
        main([*argv, "--cache-dir", str(tmp_path / "cache"), "--no-previous", *asked])


def test_export_fails_if_indexed_content_is_missing(previous_export: tuple[Path, Path, list[str]]):
    previous, _, argv = previous_export
    (previous / "content" / "more-ads.json").unlink()
    with pytest.raises(SystemExit, match="content/more-ads.json.*missing"):
        main(argv)


def test_export_can_skip_carry_over(previous_export: tuple[Path, Path, list[str]]):
    _, out, argv = previous_export
    assert main([*argv, "--no-previous"]) == 0
    assert not (out / "ads.v0.json").exists()
    assert not (out / "content").exists()
    assert not (out / "turf.v0.json").exists()


def test_export_refuses_a_previous_pack_with_another_origin(
    previous_export: tuple[Path, Path, list[str]],
):
    previous, _, argv = previous_export
    manifest = json.loads((previous / "pack.json").read_text())
    manifest["map"] = {"crs": "EPSG:32618", "origin": {"easting": 1.0, "northing": 2.0}}
    (previous / "pack.json").write_text(json.dumps(manifest))
    with pytest.raises(SystemExit):
        main(argv)
    assert main([*argv, "--new-origin"]) == 0
