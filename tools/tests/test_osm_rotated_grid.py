"""A map grid turned to fit its land (add-rotated-map-grid 1.3): rotation 0 changes nothing,
a turn is clockwise about the pinned origin, and the round trip is exact."""

import json
import math

import pytest

from osm_import.pack import CHUNK_SIZE_M
from osm_import.projection import Projector
from osm_import.region import (
    RegionError,
    border_bbox,
    check_origin,
    check_siblings,
    projector_for,
)

ORIGIN = (45.6229223, -73.8194275)


def test_rotation_zero_is_the_unturned_frame():
    plain, turned = Projector.for_origin(*ORIGIN), Projector.for_origin(*ORIGIN, 0.0)
    assert plain.frame == turned.frame
    assert "grid_rotation_deg" not in plain.frame.to_dict()
    for lat, lon in [(45.63, -73.83), (45.60, -73.79)]:
        assert plain.to_local(lat, lon) == turned.to_local(lat, lon)


def test_a_quarter_turn_maps_east_to_south():
    plain, turned = Projector.for_origin(*ORIGIN), Projector.for_origin(*ORIGIN, 90.0)
    lat, lon = plain.to_latlon(1000.0, 0.0)  # 1 km east of the origin
    x, z = turned.to_local(lat, lon)
    # Turned 90° clockwise, grid +x points south and grid +z points west, so east is grid -z.
    assert x == pytest.approx(0.0, abs=1e-6)
    assert z == pytest.approx(-1000.0, abs=1e-6)
    # Grid +x (one chunk "east" in the game) is real-world south.
    south_lat, south_lon = turned.to_latlon(1000.0, 0.0)
    assert plain.to_local(south_lat, south_lon) == pytest.approx((0.0, 1000.0), abs=1e-6)


@pytest.mark.parametrize("rotation", [-45.0, 30.0, 90.0, 180.0])
def test_the_round_trip_is_within_a_millimetre(rotation):
    proj = Projector.for_origin(*ORIGIN, rotation)
    for x, z in [(0.0, 0.0), (1792.0, -3584.0), (-1792.0, 1792.0), (123.4, 567.8)]:
        lat, lon = proj.to_latlon(x, z)
        back = proj.to_local(lat, lon)
        assert back == pytest.approx((x, z), abs=1e-3)


def test_the_border_box_contains_the_turned_chunks():
    region = {
        "origin": {"lat": ORIGIN[0], "lon": ORIGIN[1]},
        "grid_rotation_deg": -45,
        "border": {"chunks": [-7, 0, 7, 7]},
    }
    proj, bbox = projector_for(region, None)
    assert proj.frame.rotation_deg == -45.0
    assert proj.frame.to_dict()["grid_rotation_deg"] == -45.0
    for cx in range(-7, 8):
        for cz in range(8):
            lat, lon = proj.to_latlon(cx * CHUNK_SIZE_M, cz * CHUNK_SIZE_M)
            assert bbox.south - 1e-7 <= lat <= bbox.north + 1e-7
            assert bbox.west - 1e-7 <= lon <= bbox.east + 1e-7
    # The box is the turned border's, not the unturned one's.
    assert bbox != border_bbox((-7, 0, 7, 7), Projector.for_origin(*ORIGIN))


def test_a_rotation_needs_a_pinned_origin():
    with pytest.raises(RegionError, match="pinned origin"):
        projector_for({"bbox": [45.6, -73.85, 45.65, -73.8], "grid_rotation_deg": 45}, None)


@pytest.mark.parametrize("bad", ["45", True, 400])
def test_a_bad_rotation_is_refused(bad):
    region = {
        "origin": {"lat": ORIGIN[0], "lon": ORIGIN[1]},
        "grid_rotation_deg": bad,
        "border": {"chunks": [0, 0, 1, 1]},
    }
    with pytest.raises(RegionError, match="grid_rotation_deg"):
        projector_for(region, None)


def test_siblings_must_share_the_rotation(tmp_path):
    origin = {"lat": ORIGIN[0], "lon": ORIGIN[1]}
    a = {"origin": origin, "grid_rotation_deg": -45, "border": {"chunks": [-7, -14, 7, 0]}}
    b = {"origin": origin, "grid_rotation_deg": 0, "border": {"chunks": [-7, 0, 7, 7]}}
    (tmp_path / "a.json").write_text(json.dumps(a))
    (tmp_path / "b.json").write_text(json.dumps(b))
    with pytest.raises(RegionError, match="one grid"):
        check_siblings(tmp_path / "a.json", a)
    b["grid_rotation_deg"] = -45
    (tmp_path / "b.json").write_text(json.dumps(b))
    check_siblings(tmp_path / "a.json", a)


def test_a_re_export_that_turns_the_grid_is_refused(tmp_path):
    proj = Projector.for_origin(*ORIGIN, -45.0)
    o = proj.frame
    manifest = {
        "map": {
            "crs": o.crs,
            "origin": {"easting": o.origin_easting, "northing": o.origin_northing},
        }
    }
    (tmp_path / "pack.json").write_text(json.dumps(manifest))
    with pytest.raises(RegionError, match="turn the pack's grid"):
        check_origin(tmp_path, o, allow_new=False)
    manifest["map"]["grid_rotation_deg"] = -45.0
    (tmp_path / "pack.json").write_text(json.dumps(manifest))
    check_origin(tmp_path, o, allow_new=False)
    check_origin(tmp_path, Projector.for_origin(*ORIGIN, 10.0).frame, allow_new=True)


def test_the_dem_grid_is_sampled_in_the_turned_frame(tmp_path):
    """A sloped plane in a UTM GeoTIFF reads the same height at one real place, turned or not."""
    np = pytest.importorskip("numpy")
    rasterio = pytest.importorskip("rasterio")
    from rasterio.transform import from_origin

    from osm_import.elevation import hrdem_source

    plain = Projector.for_origin(*ORIGIN)
    e0, n0 = plain.frame.origin_easting, plain.frame.origin_northing
    res, half = 2.0, 1500.0
    size = int(2 * half / res)
    cols, rows = np.meshgrid(np.arange(size), np.arange(size))
    east = e0 - half + (cols + 0.5) * res
    north = n0 + half - (rows + 0.5) * res
    heights = (0.01 * (north - n0) + 0.003 * (east - e0) + 30.0).astype("float32")
    tif = tmp_path / "plane.tif"
    with rasterio.open(
        tif,
        "w",
        driver="GTiff",
        width=size,
        height=size,
        count=1,
        dtype="float32",
        crs=plain.frame.crs,
        transform=from_origin(e0 - half, n0 + half, res, res),
    ) as dst:
        dst.write(heights, 1)

    region = {
        "origin": {"lat": ORIGIN[0], "lon": ORIGIN[1]},
        "grid_rotation_deg": -45,
        "border": {"chunks": [-2, -2, 2, 2]},
    }
    turned, bbox = projector_for(region, None)
    grid = hrdem_source(bbox, turned, tmp_path / "cache", url=str(tif), res=res, margin=0.0)
    for x, z in [(0.0, 0.0), (300.0, -200.0), (-400.0, 350.0)]:
        lat, lon = turned.to_latlon(x, z)
        ux, uz = plain.to_local(lat, lon)
        expected = 0.01 * (-uz) + 0.003 * ux + 30.0
        assert grid.sample(x, z) == pytest.approx(expected, abs=0.05)


def test_a_window_over_the_files_edge_keeps_its_place(tmp_path):
    """The ground is the same whether the file ends just past the region or far from it."""
    np = pytest.importorskip("numpy")
    rasterio = pytest.importorskip("rasterio")
    from rasterio.transform import from_origin

    from osm_import.elevation import hrdem_source

    region = {
        "origin": {"lat": ORIGIN[0], "lon": ORIGIN[1]},
        "border": {"chunks": [0, 0, 1, 1]},
    }
    proj, bbox = projector_for(region, None)
    x0, z0, _, _ = proj.bbox_local(bbox)
    res, size, samples = 2.0, 700, []
    for cells in (3, 200):  # how far inside the file the region starts; the read is padded by 4
        left = proj.frame.origin_easting + math.floor(x0 / res) * res - (cells + 0.4) * res
        top = proj.frame.origin_northing - math.floor(z0 / res) * res + (cells + 0.4) * res
        east = left + (np.arange(size) + 0.5) * res - proj.frame.origin_easting
        tif = tmp_path / f"{cells}.tif"
        with rasterio.open(
            tif,
            "w",
            driver="GTiff",
            width=size,
            height=size,
            count=1,
            dtype="float32",
            nodata=-32767.0,
            crs=proj.frame.crs,
            transform=from_origin(left, top, res, res),
        ) as dst:
            dst.write(np.tile(east, (size, 1)).astype("float32"), 1)  # height = metres east
        grid = hrdem_source(bbox, proj, tmp_path / "cache", url=str(tif), res=res, margin=0.0)
        samples.append(grid.sample(120.0, 100.0))
    # A grid cell's value sits at its corner, so the height reads half a cell on.
    assert samples == pytest.approx([120.0 + res / 2] * 2, abs=0.05)


def test_siblings_with_a_bbox_must_still_share_the_rotation(tmp_path):
    origin = {"lat": ORIGIN[0], "lon": ORIGIN[1]}
    a = {"origin": origin, "grid_rotation_deg": -45, "bbox": [45.6, -73.85, 45.65, -73.8]}
    b = {"origin": origin, "grid_rotation_deg": 0, "border": {"chunks": [-7, 0, 7, 7]}}
    (tmp_path / "a.json").write_text(json.dumps(a))
    (tmp_path / "b.json").write_text(json.dumps(b))
    with pytest.raises(RegionError, match="one grid"):
        check_siblings(tmp_path / "a.json", a)


def test_a_rotated_frame_passes_the_road_graph_origin_schema():
    jsonschema = pytest.importorskip("jsonschema")
    from pathlib import Path

    schema_path = Path(__file__).resolve().parents[2] / "docs/pack-format/road_graph.schema.v0.json"
    schema = json.loads(schema_path.read_text(encoding="utf-8"))
    origin_schema = schema["properties"]["meta"]["properties"]["origin"]
    jsonschema.validate(Projector.for_origin(*ORIGIN, -45.0).frame.to_dict(), origin_schema)
    jsonschema.validate(Projector.for_origin(*ORIGIN).frame.to_dict(), origin_schema)
