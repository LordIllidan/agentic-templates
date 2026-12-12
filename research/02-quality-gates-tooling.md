# Research 02: narzędzia do pilnowania jakości kodu (lint, typy, architektura, SAST/SCA/DAST, CI/CD)

Data: 2026-12-11. Kontekst: [01-agentic-template-research.md](01-agentic-template-research.md). Zasada nadrzędna: **każda reguła ma deterministyczny sygnał pass/fail, który agent widzi i potrafi naprawić.**

## 0. Model warstw (gdzie co uruchamiać)

Agent pracuje w pętli, więc szybkość decyduje o tym, gdzie narzędzie trafia.

| Warstwa | Kiedy | Budżet czasu | Co |
|---|---|---|---|
| **L0 hook agenta** | po każdej edycji (Claude `PostToolUse`) | < 2 s | formatter + szybki lint zmienionego pliku |
| **L1 pre-commit / Stop hook** | przed commitem / końcem tury | < 30 s | lint, typecheck (inkrementalnie), testy jednostkowe dotkniętego modułu, secrets |
| **L2 PR CI (blokujące)** | każdy PR | < 10 min | pełny lint + typy + testy + testy architektury + coverage diff + SAST (pattern) + SCA lockfile + lint workflowów + build obrazu |
| **L3 main / nightly** | merge / cron | bez limitu | CodeQL (głęboki SAST), DAST, skan obrazu, mutation testing, SBOM + podpis + attestation, E2E pełne, evals LLM |
| **L4 ciągłe** | stale | — | Dependency-Track (SBOM), OpenSSF Scorecard, Renovate, agenci „gardening” |

Jedna komenda `make check` (lub `just check`) = L1 + L2 lokalnie. CI woła **dokładnie te same** komendy, bez osobnej logiki w YAML.

## 1. Lintery, formattery i typy per stack

### TypeScript (Angular / React / Node)
| Cel | Rekomendacja | Uwagi |
|---|---|---|
| Format | **Prettier** lub **Biome format** | Biome = lint + format w jednym, szybki |
| Lint szybki | **Oxlint** (+ type-aware przez **tsgolint**) | Rust, ok. 50–100× szybszy od ESLint. tsgolint (typescript-go) podobno stabilny, pokrywa 59/61 reguł type-aware typescript-eslint (do weryfikacji) |
| Lint pełny / własne reguły | **ESLint 9 flat + typescript-eslint strict-type-checked** | Największy ekosystem pluginów. Tu piszemy **własne reguły z komunikatami dla agenta** |
| Angular | **angular-eslint**, `strictTemplates`, `strict: true` | signals, standalone, zakaz `any` |
| React | eslint-plugin-react-hooks (React Compiler rules), jsx-a11y | rozważyć zakaz `useEffect` w kodzie produktowym (wzorzec Lauren Tan) |
| Typy | `tsc --noEmit` z `strict`, `noUncheckedIndexedAccess`, `exactOptionalPropertyTypes` | docelowo tsgo (TS 7) dla szybkości |
| Granice architektury | **eslint-plugin-boundaries** (w edytorze) + **dependency-cruiser** (CI, graf) lub **Nx enforce-module-boundaries** w monorepo Nx | |
| Martwy kod | **knip** | nieużywane pliki, eksporty, zależności (agenci zostawiają śmieci) |
| Walidacja granic | **Zod / Valibot** | „parse at the boundary” |

Strategia: **Oxlint jako L0/L1 (szybko), ESLint z regułami custom/type-aware jako L2.** Oxlint ma tryb wyłączania reguł zdublowanych w ESLint (`eslint-plugin-oxlint`).

### Java (Spring Boot)
| Cel | Rekomendacja |
|---|---|
| Format | **Spotless** + google-java-format / palantir-java-format |
| Bugi w czasie kompilacji | **Error Prone** (+ Picnic Error Prone Support) |
| Null safety | **NullAway + JSpecify** (`@NullMarked` per pakiet) |
| Bytecode | **SpotBugs + FindSecBugs** |
| Styl / best practices | **PMD** (Checkstyle opcjonalnie, nie dublować ze Spotless) |
| Architektura | **ArchUnit** (testy JUnit: warstwy, cykle, nazewnictwo) + **Spring Modulith** (`ApplicationModules.verify()`) |
| Mutation | **PIT (pitest)** inkrementalnie na PR |
| Build | Gradle z version catalog, `-Werror` |

### .NET (ASP.NET Core)
| Cel | Rekomendacja |
|---|---|
| Ustawienia globalne | `Directory.Build.props`: `Nullable=enable`, `TreatWarningsAsErrors=true`, `AnalysisLevel=latest-all`, `EnforceCodeStyleInBuild=true` |
| Analizatory | wbudowane **NetAnalyzers (CA)**, **Meziantou.Analyzer**, **Roslynator**, **SonarAnalyzer.CSharp** (darmowy NuGet) |
| Format | `dotnet format` + `.editorconfig` (severity reguł tutaj) |
| Architektura | **ArchUnitNET** lub **NetArchTest.eNhancedEdition** + osobne projekty per warstwa (kompilator pilnuje referencji) |
| Pakiety | Central Package Management (`Directory.Packages.props`), `NuGetAudit` (wbudowany audyt podatności w restore), lock files |
| Mutation | **Stryker.NET** |
| Własne reguły | własny Roslyn analyzer w `tools/analyzers` (komunikat = instrukcja naprawy) |

### Rust
| Cel | Rekomendacja |
|---|---|
| Format | `rustfmt` |
| Lint | **clippy** z `[workspace.lints]` w `Cargo.toml` (`pedantic` warn, `unwrap_used`/`expect_used` deny w kodzie produkcyjnym, `-D warnings` w CI) |
| Unsafe | `#![forbid(unsafe_code)]` domyślnie, **cargo-geiger** do raportu |
| Zależności | **cargo-deny** (licencje, bany, źródła, advisories) — wystarcza dla większości. **cargo-audit** opcjonalnie. **cargo-vet** tylko przy wysokich wymaganiach |
| Nieużywane deps | **cargo-machete** / cargo-udeps |
| Testy | **cargo-nextest**, **cargo-llvm-cov**, **cargo-mutants**, proptest |
| SemVer (biblioteki) | **cargo-semver-checks** |
| Architektura | granice crate'ów w workspace + `pub(crate)`; zależności między crate'ami = graf jawny w `Cargo.toml` |

### Python (FastAPI / LangGraph / DeepAgents)
| Cel | Rekomendacja |
|---|---|
| Pakiety / env | **uv** (lockfile, `uv sync --locked`) |
| Lint + format | **ruff** (szeroki zestaw reguł: `E,F,I,B,UP,S,SIM,RUF,PL,ANN,...`) |
| Typy | **pyright strict** (najbardziej dojrzały) lub **ty** (Astral; doniesienia o 1.0 w XII 2026, do weryfikacji). mypy tylko przy pluginach (np. Django) |
| Architektura | **import-linter** (kontrakty layers/forbidden/independence) |
| Walidacja granic | **Pydantic v2** |
| Testy | pytest, pytest-cov, hypothesis, **mutmut** |
| Bezpieczeństwo kodu | ruff `S` (reguły bandit) + Semgrep/Opengrep |
| Deps audit | **pip-audit** / OSV-Scanner na `uv.lock`, **deptry** (nieużywane/brakujące deps) |

## 2. Bezpieczeństwo: SAST / SCA / sekrety / IaC / kontenery / DAST

| Kategoria | L1-L2 (szybkie, na PR) | L3 (głębokie) | Uwagi |
|---|---|---|---|
| **SAST** | **Opengrep** (fork Semgrep CE, LGPL, zgodny z regułami Semgrep) lub Semgrep CE + własne reguły | **CodeQL** (darmowy dla OSS, płatny GHAS dla prywatnych) | Semgrep/Opengrep = też silnik **własnych reguł architektury** dla wszystkich języków naraz |
| **Sekrety** | **Gitleaks** lub **Betterleaks** (następca od autora Gitleaks, czyta `.gitleaks.toml`, młody) w pre-commit | **TruffleHog** (weryfikuje, czy sekret jest aktywny) na pełnej historii | + GitHub push protection; `permissions.deny Read(.env)` dla agenta |
| **SCA (deps)** | **OSV-Scanner** na lockfile'ach (mało false positive) + natywne: `npm audit`/`pnpm audit`, `NuGetAudit`, `cargo-deny`, `pip-audit` | **Dependency-Track** (ciągła analiza SBOM, VEX) | |
| **Supply chain (npm/pypi)** | **cooldown / minimumReleaseAge** (pnpm 11 domyślnie 1 dzień, ustawić np. 3–7 dni; uv `exclude-newer`), lockfile-only installs, `ignore-scripts` | Socket.dev (płatny, wykrywa malware w minutach) | Ataki 2025–26 (Shai-Hulud, TanStack, Axios, LiteLLM): większość wykryta w ciągu godzin–dni |
| **Licencje** | cargo-deny, license-checker / ScanCode | ORT (OSS Review Toolkit) przy dużej skali | |
| **IaC** | **Checkov** (Terraform, K8s, Helm, Dockerfile) | | KICS action też był skompromitowany w III 2026, pinować SHA |
| **Kontenery** | **hadolint** (Dockerfile) | **Grype** na obrazie (+ **Syft** → SBOM CycloneDX) | obrazy bazowe distroless / Chainguard / Wolfi |
| **Trivy** | — | ostrożnie | **III 2026: kompromitacja `trivy-action` (75/76 tagów) i release 0.69.4–0.69.6** (CVE-2026-33634). Jeśli używać: przypięty SHA, zweryfikowana wersja. Domyślnie wybieram Grype+Syft+OSV-Scanner |
| **DAST** | — | **OWASP ZAP** (baseline/API scan z importem OpenAPI) + **Nuclei** (szablony znanych CVE) na środowisku efemerycznym | StackHawk = ZAP w ładniejszym opakowaniu (płatny) |
| **AI pentest** | — | **Strix** (`usestrix/strix`, Apache-2.0, PyPI `strix-agent`): agenci LLM w sandboxie Docker (Kali + proxy Caido), white-box (`-t ./`) + black-box (`-t URL`), import OpenAPI, `--fail-on`, `--max-budget`, `--scope-mode diff` na PR | Niedeterministyczny i płatny (tokeny LLM). Kod i ruch trafiają do dostawcy LLM. Miejsce: L3 (tydzień / ręcznie / RC) na środowisku efemerycznym, uzupełnienie ZAP, nie zamiennik. Instalować z przypiętej wersji PyPI, nie `curl \| bash`. Katalog lokalny montowany jest do sandboxa z prawem zapisu |
| **Fuzzing** | — | cargo-fuzz, Jazzer (Java), SharpFuzz, Atheris/hypothesis | dla parserów/granic |

## 3. Bezpieczeństwo samego CI/CD (GitHub Actions)

- **zizmor** — statyczny analizator workflowów (template injection, `pull_request_target`, szerokie `permissions`, niepinowane akcje). Blokujący w trybie `pedantic`. Thoughtworks Radar: Adopt.
- **Pinowanie akcji do pełnego SHA** (+ komentarz z wersją), aktualizacje tylko przez Dependabot/Renovate. Narzędzia: **pinact**, polityka org „require SHA pinning”.
- **StepSecurity harden-runner** — egress `block` z allowlistą.
- `permissions: {}` domyślnie na poziomie workflow, nadawane per job. OIDC do chmury zamiast długich sekretów.
- **actionlint** — poprawność składni workflowów.
- **OpenSSF Scorecard** — okresowa ocena repo.
- **Artefakty:** SBOM (Syft/CycloneDX), podpis **cosign** (Sigstore keyless), **GitHub artifact attestations / SLSA provenance**.
- **Renovate** (lepszy od Dependabot dla monorepo): grupowanie, `minimumReleaseAge`, automerge patchy przy zielonym CI.

## 4. Platformy agregujące (opcjonalnie)

| Narzędzie | Plus | Minus |
|---|---|---|
| **SonarQube Community Build** (self-host, free) | quality gate, ~20 języków, darmowe | brak analizy branchy i dekoracji PR w wersji free |
| SonarQube Cloud / Server Dev | PR decoration, „AI Code Assurance” | płatne |
| Codacy | MCP „Guardrails” dla agentów | self-host tylko w drogim planie |
| DeepSource | AI review + autofix | brak konfigurowalnego gate'u |
| **DefectDojo** (OSS) | agreguje wyniki wszystkich skanerów | serwer do utrzymania |

Rekomendacja: **nie zaczynać od platformy.** Najpierw narzędzia CLI w `make check` + SARIF upload do GitHub Code Scanning (darmowy widok dla wszystkich skanerów). Platformę dodać, gdy powstanie kilka systemów.

## 5. Testy jako bramki

- **Coverage diff** (nie globalny próg): `diff-cover` / Codecov patch coverage ≥ 80% na zmienionych liniach.
- **Mutation testing** (Stryker JS/.NET, PIT, cargo-mutants, mutmut): agent potrafi pisać testy, które niczego nie sprawdzają; mutanty to wykrywają. Inkrementalnie na PR, pełne nocą.
- **Contract testing / API:** OpenAPI jako źródło (generowany klient FE), **Spectral** (lint OpenAPI), **oasdiff** (breaking changes), Schemathesis (property-based na API).
- **E2E:** **Playwright** (+ MCP dla agenta), testcontainers do baz.
- **Architektura:** ArchUnit / ArchUnitNET / import-linter / dependency-cruiser jako testy w zwykłym suite.
- **LLM / agenty:** **promptfoo** (evals + red teaming, GitHub Action; od 2026 część OpenAI, nadal MIT), **DeepEval** (pytest-native), **garak** (skan podatności modelu), LangSmith/OpenEvals dla trajektorii agentów LangGraph. Evals jako `make eval` z progiem.

## 6. Hooki i konfiguracja agenta (spięcie z bramkami)

```jsonc
// .claude/settings.json (szkic)
{
  "hooks": {
    "PostToolUse": [{ "matcher": "Edit|Write", "hooks": [{ "type": "command", "command": "make fmt-file FILE=$CLAUDE_FILE" }] }],
    "Stop":        [{ "hooks": [{ "type": "command", "command": "make check-fast" }] }]   // exit 2 => agent wraca do pracy
  },
  "permissions": { "deny": ["Read(./.env)", "Read(./**/secrets/**)", "Edit(./**/migrations/applied/**)"] }
}
```

- `lefthook` (szybki, wielojęzyczny) lub `pre-commit` jako menedżer hooków git, wspólny dla ludzi i agentów.
- Wyjście narzędzi: krótkie, z `file:line` i instrukcją naprawy. Długie raporty → plik, agent dostaje podsumowanie.
- Każda powtarzająca się uwaga z review → nowa reguła (ESLint custom rule, Roslyn analyzer, ArchUnit test, reguła Opengrep) z komunikatem „co zrobić zamiast”.

## 7. Wstępne rekomendacje „default” do templatów

| Obszar | Wybór domyślny |
|---|---|
| Task runner | `just` (wieloplatformowy, Windows OK) lub Makefile; jedna komenda `check` |
| Git hooks | lefthook |
| SAST | Opengrep (PR) + CodeQL (nightly) |
| Sekrety | Gitleaks (pre-commit) + TruffleHog (nightly) |
| SCA | OSV-Scanner + natywne audyty + cooldown + Renovate |
| Kontenery | hadolint + Syft + Grype, obrazy distroless/Chainguard |
| IaC | Checkov |
| DAST | ZAP API scan + Nuclei na env efemerycznym; Strix (AI pentest) tygodniowo / przed release, z limitem budżetu |
| CI security | zizmor + actionlint + pinact + harden-runner + Scorecard |
| Artefakty | SBOM CycloneDX + cosign + attestations |
| Raportowanie | SARIF → GitHub Code Scanning; SonarQube CB opcjonalnie |

## 8. Do weryfikacji przed finalnym wyborem
- Status stabilności **tsgolint/oxlint type-aware** i **ty 1.0** (źródła sprzeczne co do dat).
- Czy repo będzie na GitHub (CodeQL, Code Scanning, attestations) czy GitLab/Azure DevOps (inne odpowiedniki).
- Budżet na płatne narzędzia (Socket, Sonar Dev, GHAS dla prywatnych repo).
- Betterleaks vs Gitleaks: Betterleaks młody, sponsorowany przez Aikido.

## Źródła
- SAST: [Opengrep vs Semgrep](https://appsecsanta.com/opengrep-vs-semgrep), [Semgrep vs CodeQL 2026](https://konvu-website.pages.dev/compare/semgrep-vs-codeql), [Codacy: Opengrep vs Semgrep](https://dev.to/codacy/opengrep-vs-semgrep-some-thoughts-140m)
- Trivy incident: [Aqua](https://www.aquasec.com/blog/trivy-supply-chain-attack/), [GHSA-69fq-xp46-6x23](https://github.com/aquasecurity/trivy/security/advisories/GHSA-69fq-xp46-6x23), [Wiz](https://www.wiz.io/de-de/blog/trivy-compromised-teampcp-supply-chain-attack), [Socket](https://socket.dev/blog/trivy-under-attack-again-github-actions-compromise)
- JS lint: [Oxlint type-aware](https://oxc.rs/blog/2025-12-08-type-aware-alpha), [InfoQ tsgolint](https://infoq.com/news/2026/09/tsgolint-oxlint-typescript), [tsgolint](https://github.com/oxc-project/tsgolint), [eslint-plugin-boundaries](https://github.com/javierbrea/eslint-plugin-boundaries), [Nx module boundaries](https://nx.dev/recipes/enforce-module-boundaries), [dependency-cruiser (Xebia)](https://xebia.com/blog/taking-frontend-architecture-serious-with-dependency-cruiser/)
- Python: [Astral ty](https://astral.sh/blog/ty), [porównanie type checkerów](https://pydevtools.com/handbook/explanation/how-do-mypy-pyright-and-ty-compare/)
- Sekrety: [Betterleaks (The New Stack)](https://thenewstack.io/betterleaks-open-source-secret-scanner/), [Gitleaks vs TruffleHog](https://appsecsanta.com/secret-scanning-tools/gitleaks-vs-trufflehog)
- DAST: [ZAP alternatives](https://www.appsecsanta.com/zap-alternatives), [Escape: top DAST tools](https://escape.tech/blog/top-dast-tools)
- CI security: [zizmor (Thoughtworks Radar)](https://www.thoughtworks.com/radar/tools/zizmor), [Trail of Bits zizmor](https://blog.trailofbits.com/2026/05/22/we-hardened-zizmors-github-actions-static-analyzer/), [Packagist + zizmor](https://blog.packagist.com/securing-our-github-actions-workflows-with-zizmor/), [pinact](https://dev.classmethod.jp/en/articles/hardening-github-actions-with-pinact-commit-sha-semver/)
- Java: [JabRef ADR nullness](https://devdocs.jabref.org/decisions/0053-nullness-checking-framework.html), [OmegaT ADR static analysis](https://omegat.readthedocs.io/en/latest/adr/2025003.StaticCodeAnalysis.html)
- .NET: [MS code analysis overview](https://learn.microsoft.com/en-us/dotnet/fundamentals/code-analysis/overview), [Meziantou.Analyzer](https://nuget.org/packages/Meziantou.Analyzer), [Roslynator](https://www.nuget.org/packages/Roslynator.Analyzers/)
- Rust: [Rust supply chain goals 2026](https://rust-lang.github.io/rust-project-goals/2026/roadmap-secure-your-supply-chain.html), [cargo-vet](https://www.github.com/mozilla/cargo-vet), [Trail of Bits Rust supply chain](https://trailofbits.github.io/testing-handbook-preview/pr-preview/pr-128/docs/languages/rust/lang-rust-supply-chain-analysis/)
- SCA: [OSV-Scanner vs Grype](https://appsecsanta.com/sca-tools/osv-scanner-vs-grype), [CI scanning z Grype/Trivy/OSV](https://helpmetest.com/blog/dependency-vulnerability-scanning-ci-grype-trivy-osv/)
- Supply chain npm: [Socket: dependency cooldown](https://socket.dev/glossary/dependency-cooldown), [Datadog: cooldowns](https://securitylabs.datadoghq.com/articles/dependency-cooldowns/), [Nesbitt: package managers need to cool down](https://nesbitt.io/2026/03/04/package-managers-need-to-cool-down.html), [pnpm supply chain](https://pnpm.io/supply-chain-security)
- Platformy: [Codacy vs SonarQube 2026](https://dev.to/rahulxsingh/codacy-vs-sonarqube-code-quality-platforms-compared-2026-35d2), [DeepSource vs SonarQube](https://dev.to/rahulxsingh/deepsource-vs-sonarqube-static-analysis-compared-b1a)
- LLM evals: [promptfoo](https://github.com/promptfoo/promptfoo), [Braintrust: red teaming tools 2026](https://www.braintrust.dev/articles/best-llm-red-teaming-tools-2026)
- Linters dla agentów: [Factory: using linters to direct agents](https://www.factory.ai/using-linters-to-direct-agents)
- AI pentest: [Strix (GitHub)](https://github.com/usestrix/strix), [Strix CLI](https://docs.strix.ai/usage/cli), [Strix GitHub Actions](https://docs.strix.ai/integrations/github-actions)
