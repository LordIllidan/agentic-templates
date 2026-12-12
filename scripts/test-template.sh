#!/usr/bin/env bash
# Renders the angular-mf template variants and runs their quality gates.
# Used locally and in this repo's CI.
#
# Usage: scripts/test-template.sh [out_dir] [recipes] [--integration]
#   out_dir        where to render (default: ./.template-test, git-ignored)
#   recipes        space-separated `just` recipes to run in each repo (default: "check")
#   --integration  also run the shell + remote composition test (needs Playwright browsers)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$ROOT/.template-test}"
RECIPES="${2:-check}"
INTEGRATION="${3:-}"
TEMPLATE="$ROOT/templates/angular-mf"
REMOTE_PORT=4201

mkdir -p "$OUT"

render() {
  local dir="$1"
  shift
  echo "::group::render $dir"
  copier copy --trust --defaults --overwrite --quiet "$@" "$TEMPLATE" "$OUT/$dir"
  echo "::endgroup::"
}

# Defaults on purpose: the default remote ("example", port 4201) is what the default shell registers.
render shell-app --data app_kind=shell
render mfe-example --data app_kind=remote

for dir in shell-app mfe-example; do
  echo "::group::$dir: install + $RECIPES"
  (
    cd "$OUT/$dir"
    pnpm install --reporter=append-only
    if [[ "$RECIPES" == *e2e* || "$INTEGRATION" == "--integration" ]]; then
      pnpm exec playwright install ${CI:+--with-deps} chromium
    fi
    for recipe in $RECIPES; do
      just "$recipe"
    done
  )
  echo "::endgroup::"
done

if [[ "$INTEGRATION" == "--integration" ]]; then
  echo "::group::integration: shell + remote composition"
  (cd "$OUT/mfe-example" && pnpm exec ng serve --port "$REMOTE_PORT" >"$OUT/remote-serve.log" 2>&1) &
  for _ in $(seq 1 90); do
    curl -sf "http://localhost:$REMOTE_PORT/remoteEntry.json" >/dev/null && break
    sleep 2
  done
  cp "$ROOT/scripts/integration/composition.spec.ts" "$OUT/shell-app/e2e/composition.spec.ts"
  status=0
  (cd "$OUT/shell-app" && pnpm exec playwright test e2e/composition.spec.ts) || status=$?
  rm -f "$OUT/shell-app/e2e/composition.spec.ts"
  (cd "$OUT/shell-app" && node scripts/check-shared-compat.mjs "http://localhost:$REMOTE_PORT/remoteEntry.json") || status=$?
  # Stop the remote dev server.
  if command -v powershell.exe >/dev/null 2>&1; then
    powershell.exe -NoProfile -Command "Get-NetTCPConnection -LocalPort $REMOTE_PORT -State Listen -ErrorAction SilentlyContinue | ForEach-Object { Stop-Process -Id \$_.OwningProcess -Force }" || true
  else
    pkill -f "ng serve --port $REMOTE_PORT" || true
  fi
  echo "::endgroup::"
  [[ $status -eq 0 ]] || exit $status
fi

echo "All template variants passed: $RECIPES ${INTEGRATION}"
