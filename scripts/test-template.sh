#!/usr/bin/env bash
# Moved to the template repo: templates/angular-mf/ci/test-template.sh (also run by that repo's CI).
# Usage: scripts/test-template.sh [out_dir] [options...]   (options: see the template's script)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
exec bash "$ROOT/templates/angular-mf/ci/test-template.sh" "${1:-$ROOT/.template-test}" "${@:2}"
