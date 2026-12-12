#!/usr/bin/env bash
# Renders the dotnet-api template (default + dotted namespace variant) and runs the generated repo's gates.
# Used locally and in this repo's CI. Needs Docker (integration tests use Testcontainers).
#
# Usage: scripts/test-dotnet-template.sh [out_dir] [--docker]
#   out_dir   where to render (default: ./.template-test/dotnet, git-ignored)
#   --docker  run the gates inside the .NET SDK Linux container instead of the host
#             (same as CI; use it where Windows Smart App Control blocks freshly built DLLs)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$ROOT/.template-test/dotnet}"
MODE="${2:-}"
TEMPLATE="$ROOT/templates/dotnet-api"
SDK_IMAGE="mcr.microsoft.com/dotnet/sdk:10.0"

mkdir -p "$OUT"

render() {
  local dir="$1"
  shift
  echo "::group::render $dir"
  rm -rf "${OUT:?}/${dir:?}"
  # --docker: the Copier task (CSharpier) runs in the container instead (SAC may block it on Windows).
  local skip=()
  [[ "$MODE" == "--docker" ]] && skip=(--skip-tasks)
  copier copy --trust --defaults --quiet "${skip[@]}" "$@" "$TEMPLATE" "$OUT/$dir"
  echo "::endgroup::"
}

run_gates() {
  local dir="$1" solution="$2"
  echo "::group::$dir: gates"
  if [[ "$MODE" == "--docker" ]]; then
    local path="$OUT/$dir"
    command -v cygpath >/dev/null 2>&1 && path="$(cygpath -w "$path")"
    # Same steps as `just check` (just is not in the SDK image); contract-check needs git history.
    MSYS_NO_PATHCONV=1 docker run --rm \
      -v "$path:/src" -v /var/run/docker.sock:/var/run/docker.sock \
      -e TESTCONTAINERS_HOST_OVERRIDE=host.docker.internal -e CI=true -w /src "$SDK_IMAGE" \
      bash -euc "export PATH=\$PATH:/root/.dotnet/tools
        dotnet tool restore
        dotnet csharpier format . >/dev/null
        dotnet csharpier check .
        dotnet build --nologo
        dotnet test --solution $solution --no-build --results-directory /src/TestResults --coverage --coverage-output-format cobertura
        dotnet reportgenerator -reports:'TestResults/*.cobertura.xml' -targetdir:coverage -reporttypes:'TextSummary;Cobertura' -assemblyfilters:'-*Tests' -classfilters:'-*.Migrations.*' -filefilters:'-*/obj/*;-*.g.cs;-*.generated.cs' -verbosity:Warning
        sh scripts/check-coverage.sh 80 75"
  else
    (cd "$OUT/$dir" && just check)
  fi
  echo "::endgroup::"
}

render svc-example
render svc-contoso-orders --data project_name=svc-contoso-orders --data root_namespace=Contoso.Orders

run_gates svc-example Example.slnx
run_gates svc-contoso-orders Contoso.Orders.slnx

echo "All dotnet-api variants passed ${MODE}"
