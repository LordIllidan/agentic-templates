#!/usr/bin/env bash
# GitHub rulesets for this hub and the template repos: main changes only through pull requests, no force-push
# or deletion, no bypass. Template repos also require their self-test (`.github/workflows/template.yml`) to
# pass on the latest commit. Rulesets on private repositories need GitHub Pro/Team (or public repositories).
# Usage: scripts/protect-repos.sh   (gh logged in as the owner; safe to re-run)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
name="protect-default-branch"

apply() { # repo checks-json
  local repo="$1" required="$2" ruleset id
  ruleset="$(jq -n --arg name "$name" --argjson required "$required" '{
    name: $name, target: "branch", enforcement: "active", bypass_actors: [],
    conditions: { ref_name: { include: ["~DEFAULT_BRANCH"], exclude: [] } },
    rules: ([
      { type: "deletion" },
      { type: "non_fast_forward" },
      { type: "pull_request", parameters: {
          required_approving_review_count: 0, dismiss_stale_reviews_on_push: true,
          require_code_owner_review: false, require_last_push_approval: false,
          required_review_thread_resolution: true } }
    ] + (if ($required | length) > 0 then [{ type: "required_status_checks", parameters: {
          strict_required_status_checks_policy: true, required_status_checks: $required } }] else [] end))
  }')"
  id="$(gh api "repos/$repo/rulesets" --jq ".[] | select(.name == \"$name\") | .id")"
  if [ -n "$id" ]; then
    printf '%s' "$ruleset" | gh api --method PUT "repos/$repo/rulesets/$id" --input - > /dev/null
  else
    printf '%s' "$ruleset" | gh api --method POST "repos/$repo/rulesets" --input - > /dev/null
  fi
  echo "$repo: pull requests only; required checks: $(printf '%s' "$required" | jq -r 'map(.context) | join(", ") | if . == "" then "none" else . end')"
}

hub="$(gh repo view --json nameWithOwner --jq .nameWithOwner)"
apply "$hub" '[]'

for dir in "$ROOT"/templates/*/; do
  repo="$(git -C "$dir" remote get-url origin | sed -E 's#^(https://github.com/|git@github.com:)##; s#\.git$##')"
  checks="$(awk '/^jobs:/ { jobs = 1; next } jobs && /^    name:/ { sub(/^    name:[[:space:]]*/, ""); print }' \
    "$dir/.github/workflows/template.yml" | jq -R '{context: .}' | jq -s .)"
  apply "$repo" "$checks"
done
