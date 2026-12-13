#!/usr/bin/env bash
# GitHub rulesets for this hub and the template repos: main changes only through pull requests, no force-push
# or deletion, no bypass. Template repos also require their self-test (`.github/workflows/template.yml`) to
# pass on the latest commit. Rulesets on private repositories need GitHub Pro/Team (or public repositories).
# Usage: scripts/protect-repos.sh   (gh logged in as the owner; safe to re-run; needs only gh, no jq)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
name="protect-default-branch"

json_string() { local s="${1//\\/\\\\}"; printf '"%s"' "${s//\"/\\\"}"; }

apply() { # repo, then required check names one per line (may be empty)
  local repo="$1" checks="$2" required="" rules ruleset id line
  while IFS= read -r line; do
    [ -n "$line" ] && required+="${required:+,}{\"context\":$(json_string "$line")}"
  done <<< "$checks"
  rules='{"type":"deletion"},{"type":"non_fast_forward"},{"type":"pull_request","parameters":{"required_approving_review_count":0,"dismiss_stale_reviews_on_push":true,"require_code_owner_review":false,"require_last_push_approval":false,"required_review_thread_resolution":true}}'
  [ -z "$required" ] || rules+=",{\"type\":\"required_status_checks\",\"parameters\":{\"strict_required_status_checks_policy\":true,\"required_status_checks\":[$required]}}"
  ruleset="{\"name\":\"$name\",\"target\":\"branch\",\"enforcement\":\"active\",\"bypass_actors\":[],\"conditions\":{\"ref_name\":{\"include\":[\"~DEFAULT_BRANCH\"],\"exclude\":[]}},\"rules\":[$rules]}"

  id="$(gh api "repos/$repo/rulesets" --jq ".[] | select(.name == \"$name\") | .id")"
  if [ -n "$id" ]; then
    printf '%s' "$ruleset" | gh api --method PUT "repos/$repo/rulesets/$id" --input - > /dev/null
  else
    printf '%s' "$ruleset" | gh api --method POST "repos/$repo/rulesets" --input - > /dev/null
  fi
  echo "$repo: pull requests only; required checks: ${checks:-none}"
}

apply "$(gh repo view --json nameWithOwner --jq .nameWithOwner)" ""

for dir in "$ROOT"/templates/*/; do
  repo="$(git -C "$dir" remote get-url origin | sed -E 's#^(https://github.com/|git@github.com:)##; s#\.git$##')"
  # Check names = job name:, or the job id when it has none.
  apply "$repo" "$(awk '
    /^jobs:/ { in_jobs = 1; next }
    in_jobs && /^[^ #]/ { in_jobs = 0 }
    in_jobs && /^  [A-Za-z0-9_-]+:[[:space:]]*$/ { if (id != "") print id; id = $1; sub(/:$/, "", id); next }
    in_jobs && /^    name:/ { sub(/^    name:[[:space:]]*/, ""); print; id = ""; next }
    END { if (id != "") print id }' "$dir/.github/workflows/template.yml")"
done
