#!/usr/bin/env bash
# Puts the source art pinned in art-sources.lock.json (Code430Packs/Art-Sources) into art/:
# downloads each release zip, checks its sha256, and unpacks the files SOURCE.md lists. Files
# already matching SOURCE.md are skipped, so it is cheap to run before every check.
# Usage: scripts/fetch-art.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
( cd "$ROOT/tools" && uv run python art_sources.py )
