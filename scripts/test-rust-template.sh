#!/usr/bin/env bash
# Moved to the template repo: templates/rust-api/ci/test-template.sh (also run by that repo's CI).
# Usage: scripts/test-rust-template.sh [out_dir] [options...]   (options: see the template's script)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
exec bash "$ROOT/templates/rust-api/ci/test-template.sh" "${1:-$ROOT/.template-test/rust}" "${@:2}"
