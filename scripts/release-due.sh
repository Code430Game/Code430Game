#!/usr/bin/env bash
# Says whether a game release is due under docs/releasing.md: 10 game changes since the last
# v* tag, or 2 weeks with at least one. Exits 1 when a release is due, 0 otherwise.
# Usage: scripts/release-due.sh [ref]   (default: origin/main if it exists, else HEAD)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
MAX_CHANGES=10
MAX_DAYS=14
REF="${1:-$(git rev-parse -q --verify origin/main >/dev/null && echo origin/main || echo HEAD)}"
TAG="$(git describe --tags --abbrev=0 --match 'v[0-9]*' "$REF" 2>/dev/null || true)"
if [ -z "$TAG" ]; then
  echo "no v* tag yet: release due"
  exit 1
fi
# Game changes: feat, fix, perf and packs commits (with or without a scope). Squash merges
# keep the PR title as the subject, so this counts merged PRs.
CHANGES="$(git log --format=%s "$TAG..$REF" | grep -cE '^(feat|fix|perf|packs)(\(|:|!)' || true)"
TAG_TIME="$(git log -1 --format=%ct "$TAG")"
DAYS=$(( ($(date +%s) - TAG_TIME) / 86400 ))
echo "last release $TAG, $DAYS days ago; $CHANGES game changes since on $REF"
if [ "$CHANGES" -ge "$MAX_CHANGES" ] || { [ "$CHANGES" -gt 0 ] && [ "$DAYS" -ge "$MAX_DAYS" ]; }; then
  echo "release due (docs/releasing.md)"
  exit 1
fi
echo "no release due yet"
