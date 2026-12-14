#!/usr/bin/env bash
# Lives in the template repo: templates/knowledge-base/ci/test-template.sh (also run by that repo's CI).
# Usage: scripts/test-knowledge-base-template.sh [out_dir]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
exec bash "$ROOT/templates/knowledge-base/ci/test-template.sh" "${1:-$ROOT/.template-test/knowledge-base}"
