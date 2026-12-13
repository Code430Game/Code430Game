"""Source art fetched from Code430Packs/Art-Sources (art-sources.lock.json)."""

import hashlib
import io
import json
import zipfile
from pathlib import Path

import pytest

import art_sources


def _source(tmp_path: Path, data: bytes) -> tuple[Path, dict, bytes]:
    folder = tmp_path / "art" / "someone" / "pack"
    folder.mkdir(parents=True)
    digest = hashlib.sha256(data).hexdigest()
    (folder / "SOURCE.md").write_text(f"License: CC0\n```\n{digest}  clip.glb\n```\n")
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as z:
        z.writestr("clip.glb", data)
        z.writestr("License.txt", "CC0")
    archive = buf.getvalue()
    source = {
        "folder": "art/someone/pack",
        "asset": "pack.zip",
        "sha256": hashlib.sha256(archive).hexdigest(),
        "files": ["clip.glb"],
    }
    return folder, source, archive


def test_a_missing_file_is_unpacked_and_checked(tmp_path: Path) -> None:
    folder, source, archive = _source(tmp_path, b"glTF clips")
    assert art_sources.missing(source, tmp_path) == ["clip.glb"]
    art_sources.unpack(source, archive, tmp_path)
    assert (folder / "clip.glb").read_bytes() == b"glTF clips"
    assert art_sources.missing(source, tmp_path) == []


def test_a_changed_file_is_fetched_again(tmp_path: Path) -> None:
    folder, source, _ = _source(tmp_path, b"glTF clips")
    (folder / "clip.glb").write_bytes(b"something else")
    assert art_sources.missing(source, tmp_path) == ["clip.glb"]


def test_a_zip_that_is_not_the_locked_one_is_refused(tmp_path: Path) -> None:
    _, source, archive = _source(tmp_path, b"glTF clips")
    with pytest.raises(ValueError, match="differs from the lock"):
        art_sources.unpack(source, archive + b"x", tmp_path)


def test_every_locked_source_has_its_receipts() -> None:
    for s in json.loads(art_sources.LOCK.read_text())["sources"]:
        folder = art_sources.ROOT / s["folder"]
        assert (folder / "SOURCE.md").exists(), s["folder"]
        # the pack's own licence file, or (when the download had none) a receipt section
        receipt = "## Receipt" in (folder / "SOURCE.md").read_text(encoding="utf-8")
        assert (folder / "License.txt").exists() or receipt, s["folder"]
        assert set(s["files"]) <= set(art_sources.expected_hashes(folder)), s["folder"]
