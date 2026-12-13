# Template repository: agent guide

This repo contains Copier templates (`templates/*`) and the research behind them (`research/*`).
Generated repos are the product; the template is only correct if the rendered output passes its gates.

## Commands

- `scripts/test-template.sh [out] "check" ` — render shell + remote variants of `angular-mf` and run `just check`.
- `scripts/test-template.sh [out] "check e2e" --integration` — plus e2e and a real shell<->remote composition test.
  Run this before claiming a template change works.
- `scripts/test-dotnet-template.sh [out] [--docker]` — render `dotnet-api` (default + `Contoso.Orders` namespace) and run
  `just check` (needs Docker). `--docker` runs the gates in the .NET SDK Linux container: use it on Windows when
  Smart App Control blocks freshly built unsigned DLLs (`0x800711C7`).
- `scripts/test-java-template.sh [out] [--docker]` — render `java-api` (default + `com.contoso.orders`) and run
  `just check` (needs Docker); `--docker` runs the gates in an `eclipse-temurin:25-jdk` container.

- The hub scripts wrap `templates/<name>/ci/test-template.sh`; each template repo runs it in its own CI
  (`.github/workflows/template.yml`).

## Rules

- `templates/*` are git submodules (one repo per template). Commit and push template changes inside the
  submodule first, then commit the updated submodule pointer in this repo.
- Never commit or push to `main` (hub or template repos). Work on a branch, open a pull request, wait for its
  checks (template repos: the `template.yml` self-test) to pass; a human merges. Bump the submodule pointer only
  to a merged, green commit. `scripts/protect-repos.sh` makes GitHub enforce this (needs public repos or Pro).

- Jinja delimiters are `[[ ]]`, `[% %]`, `[# #]` (see `templates/angular-mf/copier.yml`). `{{ }}` is literal
  (Angular templates, GitHub Actions, just). Literal `[[` (e.g. JS nested arrays) needs `[% raw %]`.
- Files needing variables end with `.jinja`. Variant-specific files/dirs use conditional names, e.g.
  `src/[% if app_kind == 'shell' %]app[% endif %]/`.
- Keep files LF. On Windows, write files with LF (Python: `write_bytes`), not `write_text`.
- Rendered output must be Prettier-clean; port formatting fixes back into the template.
- `dotnet-api`: C# formatting is normalized by a Copier task (`dotnet csharpier format .`) because CSharpier sorts
  usings by namespace. Files with backslashes (regex, JSON) are written with an editor, not shell heredocs.
- Pin GitHub Actions to full commit SHAs with a version comment.
- Research docs are in Polish; template code, comments and agent docs in English, UI texts in Polish.
