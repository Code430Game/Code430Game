#!/usr/bin/env bash
# Usage: scripts/capture-officer-reach.sh [--mute] [--dry-run]
# Captures front-three-quarter and side views of the clean arrest reach with muted audio.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
exec "$ROOT/scripts/capture-police-net.sh" --officer-reach "$@"
