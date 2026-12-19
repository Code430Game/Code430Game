"""Fetches the source art pinned in art-sources.lock.json (kept in Code430Packs/Art-Sources).

Each source's files are checked against the sha256 in its folder's SOURCE.md; a missing or
different file downloads the release zip, checks the zip's sha256 from the lock, and unpacks
the listed files. Public releases need no token.

Usage (from tools/): uv run python art_sources.py [--check]
"""

from __future__ import annotations

import argparse
import hashlib
import http.client
import io
import json
import re
import sys
import time
import urllib.error
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LOCK = ROOT / "art-sources.lock.json"
HASH_LINE = re.compile(r"^([0-9a-f]{64})\s+(\S.*)$", re.MULTILINE)


def _sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def expected_hashes(folder: Path) -> dict[str, str]:
    text = (folder / "SOURCE.md").read_text(encoding="utf-8")
    return {name.strip(): digest for digest, name in HASH_LINE.findall(text)}


def missing(source: dict, root: Path = ROOT) -> list[str]:
    """The source's files that are absent or differ from SOURCE.md."""
    folder = root / source["folder"]
    want = expected_hashes(folder)
    out = []
    for name in source["files"]:
        path = folder / name
        if name not in want:
            raise ValueError(f"{source['folder']}/{name}: not listed in SOURCE.md")
        if not path.exists() or _sha256(path.read_bytes()) != want[name]:
            out.append(name)
    return out


def unpack(source: dict, archive: bytes, root: Path = ROOT) -> None:
    if _sha256(archive) != source["sha256"]:
        raise ValueError(f"{source['asset']}: sha256 differs from the lock")
    folder = root / source["folder"]
    want = expected_hashes(folder)
    with zipfile.ZipFile(io.BytesIO(archive)) as z:
        for name in source["files"]:
            data = z.read(name)
            if _sha256(data) != want[name]:
                raise ValueError(f"{source['asset']}: {name} differs from SOURCE.md")
            (folder / name).write_bytes(data)


ATTEMPTS = 4  # GitHub's release downloads time out now and then on CI runners


def download(source: dict, attempts: int = ATTEMPTS, wait_s: float = 5.0) -> bytes:
    """The release asset's bytes, retrying a timed-out or dropped connection with a growing wait."""
    url = f"https://github.com/{source['repo']}/releases/download/{source['tag']}/{source['asset']}"
    print(f"fetch {source['folder']} <- {url}")
    req = urllib.request.Request(url, headers={"User-Agent": "code430-tools"})
    for attempt in range(1, attempts + 1):
        try:
            with urllib.request.urlopen(req, timeout=120) as r:
                return r.read()
        except (
            urllib.error.URLError,
            TimeoutError,
            ConnectionError,
            http.client.IncompleteRead,
        ) as e:
            if isinstance(e, urllib.error.HTTPError) and e.code < 500:
                raise  # a missing asset won't appear on a retry
            if attempt == attempts:
                raise
            print(
                f"  {e}; retry {attempt}/{attempts - 1} in {wait_s * attempt:.0f}s", file=sys.stderr
            )
            time.sleep(wait_s * attempt)
    raise AssertionError("unreachable")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="only report what is missing")
    args = parser.parse_args(argv)
    sources = json.loads(LOCK.read_text())["sources"]
    stale = [(s, missing(s)) for s in sources]
    stale = [(s, m) for s, m in stale if m]
    if args.check:
        for s, m in stale:
            print(
                f"{s['folder']}: missing {', '.join(m)} (run scripts/fetch-art.sh)", file=sys.stderr
            )
        return 1 if stale else 0
    for s, _ in stale:
        unpack(s, download(s))
    print(f"art sources: {len(sources)} ok ({len(stale)} fetched)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
