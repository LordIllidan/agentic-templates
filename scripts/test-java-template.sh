#!/usr/bin/env bash
# Renders the java-api template (default + a different base package) and runs the generated repo's gates.
# Used locally and in this repo's CI. Needs Docker (integration tests use Testcontainers).
#
# Usage: scripts/test-java-template.sh [out_dir] [--docker]
#   out_dir   where to render (default: ./.template-test/java, git-ignored)
#   --docker  run the gates inside a JDK 25 Linux container instead of the host
#             (same as CI; use it where Windows Smart App Control blocks native build tools)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$ROOT/.template-test/java}"
MODE="${2:-}"
TEMPLATE="$ROOT/templates/java-api"
JDK_IMAGE="eclipse-temurin:25-jdk"
# Same steps as `just check` (just is not in the JDK image); contract-check needs git history.
GATES="sh gradlew --no-daemon --continue spotlessCheck build :coverage:coverageCheck"

mkdir -p "$OUT"

render() {
  local dir="$1"
  shift
  echo "::group::render $dir"
  rm -rf "${OUT:?}/${dir:?}"
  copier copy --trust --defaults --quiet "$@" "$TEMPLATE" "$OUT/$dir"
  echo "::endgroup::"
}

run_gates() {
  local dir="$1"
  echo "::group::$dir: gates"
  if [[ "$MODE" == "--docker" ]]; then
    local path="$OUT/$dir"
    command -v cygpath >/dev/null 2>&1 && path="$(cygpath -w "$path")"
    MSYS_NO_PATHCONV=1 docker run --rm \
      -v "$path:/src" -v gradle-home:/root/.gradle -v /var/run/docker.sock:/var/run/docker.sock \
      -e TESTCONTAINERS_HOST_OVERRIDE=host.docker.internal -e CI=true -w /src "$JDK_IMAGE" \
      bash -euc "$GATES"
  else
    (cd "$OUT/$dir" && just check)
  fi
  echo "::endgroup::"
}

render svc-example
render svc-contoso-orders --data project_name=svc-contoso-orders --data base_package=com.contoso.orders

run_gates svc-example
run_gates svc-contoso-orders

echo "All java-api variants passed ${MODE}"
