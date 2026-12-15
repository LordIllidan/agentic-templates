# Project templates for agent-built systems

Copier templates for the repositories of a multi-repo system (shell + micro-frontends, services,
adapters, ...) designed so coding agents get a clear map and deterministic pass/fail signals.

Research and decisions behind them: [`research/`](research/) (01 principles, 02 quality gates,
03 system level, 04 system wrapper repo, 05 legacy/external integration and events, 06 agent harness:
deterministic gates against fake-green results, 07 change review: helping a human verify AI-written
changes).

## Templates

Each template is its own repository (Copier needs `copier.yml` at the repository root), included here
as a git submodule under `templates/`:

| Template | Repository | What |
|---|---|---|
| `templates/angular-mf` | [template-angular-mf](https://github.com/LordIllidan/template-angular-mf) | Angular 22 + Native Federation v4 + Material: **shell** (host) or **remote** micro-frontend |
| `templates/dotnet-api` | [template-dotnet-api](https://github.com/LordIllidan/template-dotnet-api) | ASP.NET Core 10 service API (layered, PostgreSQL, outbox, OpenAPI standards) |
| `templates/java-api` | [template-java-api](https://github.com/LordIllidan/template-java-api) | Spring Boot 4.2 / Java 25 service API (same architecture and gates) |
| `templates/rust-api` | [template-rust-api](https://github.com/LordIllidan/template-rust-api) | Rust axum + sqlx service API (same architecture and gates) |
| `system-wrapper`, `int-adapter`, `bff`, `agent-langgraph`, ... | planned | see research/04 and research/05 §8 |

Clone with `git clone --recurse-submodules`. Change a template in its submodule, commit and push there,
then commit the new submodule pointer here. Each template repo tests itself: `.github/workflows/template.yml`
renders its variants and runs the generated repos' gates (`ci/test-template.sh`; the hub's `scripts/test-*.sh`
are local wrappers). No cross-repo token is needed.

### Verification status (2026-12-13)

All four templates pass their self-test in GitHub Actions (`template.yml`): every variant rendered, `just check`
(incl. architecture tests of the code and of the tests), angular-mf also e2e with visual QA and the real
shell + remote composition, rust-api also the image smoke test and workflow lint. Not run yet: the generated
repos' own workflows (`ci.yml`, `change-policy.yml`, `change-review.yml`, `security.yml`, `mutation.yml`) in
a real generated repository, CodeQL for Rust, mutation testing, OTLP export to a real collector.

### Change review with a visual change map

Every generated repo posts a **review pack** on each pull request. It contains the files to review first,
a Mermaid map of the change by architecture layer, a file table and test coverage, built deterministically
from git. CI also checks that the PR description explains every changed file. Documentation and a real
example: [`docs/change-review/`](docs/change-review/README.md).

## Using a template

Requirements: [Copier](https://copier.readthedocs.io) (`uv tool install copier`), Node 22.12+, pnpm,
[just](https://just.systems) (`uv tool install rust-just`).

```bash
# shell (host application)
copier copy --trust --data app_kind=shell gh:LordIllidan/template-angular-mf shell-app
# remote micro-frontend (answers: name, route, port, owner, ...)
copier copy --trust gh:LordIllidan/template-angular-mf mfe-orders
# backend service
copier copy --trust gh:LordIllidan/template-dotnet-api svc-orders
```

Then in the new repo: `just setup && just check`.

Pull later template improvements into an existing repo: `copier update --trust` (3-way merge; tag template
releases, e.g. `v0.1.0`, so updates are deliberate).

## Developing the templates

```bash
scripts/test-template.sh                              # render shell + remote, run `just check`
scripts/test-template.sh .template-test "check e2e" --integration
#   + Playwright e2e in both + shell composing the remote in a real browser
```

Template sources use `[[ var ]]` / `[% tag %]` Jinja delimiters (Angular and GitHub Actions use `{{ }}`).
Rendered output must pass Prettier: when you change a template file, render, run `pnpm exec prettier
--write .` in the output and port the formatting back.
