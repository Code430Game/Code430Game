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


class _Reply(io.BytesIO):
    def __enter__(self):
        return self

    def __exit__(self, *a):
        return False


def test_a_timed_out_download_is_retried(monkeypatch: pytest.MonkeyPatch) -> None:
    calls = []

    def urlopen(req, timeout):
        calls.append(req)
        if len(calls) < 3:
            raise art_sources.urllib.error.URLError(TimeoutError("handshake timed out"))
        return _Reply(b"zip")

    monkeypatch.setattr(art_sources.urllib.request, "urlopen", urlopen)
    source = {"folder": "f", "repo": "o/r", "tag": "t", "asset": "a.zip"}
    assert art_sources.download(source, attempts=4, wait_s=0.0) == b"zip"
    assert len(calls) == 3


def test_a_missing_asset_is_not_retried(monkeypatch: pytest.MonkeyPatch) -> None:
    calls = []

    def urlopen(req, timeout):
        calls.append(req)
        raise art_sources.urllib.error.HTTPError(req.full_url, 404, "Not Found", {}, None)

    monkeypatch.setattr(art_sources.urllib.request, "urlopen", urlopen)
    source = {"folder": "f", "repo": "o/r", "tag": "t", "asset": "a.zip"}
    with pytest.raises(art_sources.urllib.error.HTTPError):
        art_sources.download(source, attempts=4, wait_s=0.0)
    assert len(calls) == 1


def test_it_gives_up_after_the_last_attempt(monkeypatch: pytest.MonkeyPatch) -> None:
    def urlopen(req, timeout):
        raise TimeoutError("read timed out")

    monkeypatch.setattr(art_sources.urllib.request, "urlopen", urlopen)
    source = {"folder": "f", "repo": "o/r", "tag": "t", "asset": "a.zip"}
    with pytest.raises(TimeoutError):
        art_sources.download(source, attempts=2, wait_s=0.0)


def test_a_truncated_body_is_retried(monkeypatch: pytest.MonkeyPatch) -> None:
    calls = []

    class _Short(_Reply):
        def read(self, *a):
            raise art_sources.http.client.IncompleteRead(b"zi", 1)

    def urlopen(req, timeout):
        calls.append(req)
        return _Short(b"") if len(calls) == 1 else _Reply(b"zip")

    monkeypatch.setattr(art_sources.urllib.request, "urlopen", urlopen)
    source = {"folder": "f", "repo": "o/r", "tag": "t", "asset": "a.zip"}
    assert art_sources.download(source, attempts=4, wait_s=0.0) == b"zip"
    assert len(calls) == 2
