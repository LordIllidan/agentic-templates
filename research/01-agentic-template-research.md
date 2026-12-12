# Research: co powinien zawierać template projektu pod kodowanie agentami

Data: 2026-12-11. Synteza źródeł: Anthropic, OpenAI, Google, LangChain, Lauren Tan (Meta → Cursor → SpaceXAI/xAI), Addy Osmani (Google).

## 1. Najważniejsze tezy (wspólne dla wszystkich źródeł)

1. **Repo = jedyne źródło prawdy dla agenta.** Czego agent nie widzi w repo, to nie istnieje (OpenAI). Decyzje ze Slacka, z dokumentów i z głów ludzi trzeba zapisać w markdownie w repo.
2. **Deterministyczne sprawdzenia > instrukcje prozą.** Odwrócona piramida Lauren Tan, od najsilniejszej warstwy:
   architektura/API → typy, lint, kompilator, testy → weryfikacja runtime → prosa (AGENTS.md, skills).
   *„Kiedy poprawiasz agenta, zamień poprawkę w deterministyczny check, a nie w kolejną linijkę w AGENTS.md.”*
   Claude Code docs mówią to samo: jeśli agent ignoruje regułę, przenieś ją do hooka.
3. **Plik agenta to mapa, nie encyklopedia.** AGENTS.md / CLAUDE.md ma ok. 100–200 linii i zawiera wskaźniki do `docs/`. Jeden duży plik u OpenAI się nie sprawdził („too much guidance becomes non-guidance”).
4. **Progressive disclosure.** Zawsze ładowany jest tylko mały plik pamięci. Skills (`SKILL.md`) ładują się na żądanie, bo na starcie czytany jest tylko frontmatter. Reguły per ścieżka (`.claude/rules/*.md` z `paths:`).
5. **Agent musi umieć sam zweryfikować swoją pracę.** Jedna komenda zwraca pass/fail. Aplikacja startuje jedną komendą (`init.sh`), a weryfikacja E2E idzie przez przeglądarkę lub CDP. Logi, metryki i trace'y można odpytać z poziomu agenta. *„Most of my token usage goes to verification”* (Tan).
6. **Architektura warstwowa od pierwszego dnia, wymuszana mechanicznie.** Bez agentów taką architekturę odkłada się do czasu dużego zespołu. Z agentami to „early prerequisite” (OpenAI). Agent kopiuje istniejące wzorce, także złe („like weeds”).
7. **Plany i specy jako artefakty w repo.** Spec → plan → implementacja → weryfikacja (Conductor, Spec Kit, Osmani, Claude docs „interview me → SPEC.md”).
8. **Ciągła walka z entropią.** Agenci „doc-gardening” i cleanup, tech-debt tracker, quality score per domena. Przy nowym długu najpierw lint rule („stop the bleeding”), potem migracja starych miejsc.
9. **Zaufanie przed równoległością.** Najpierw dopracowana wewnętrzna pętla jednego agenta, dopiero potem 10+ agentów równolegle. *„If your inner loop produces slop, automating it produces more slop.”*

## 2. Proponowany szkielet (warstwa wspólna dla wszystkich stacków)

```
/
├── AGENTS.md                  # ~100 linii: mapa, komendy, gotchas. CLAUDE.md -> import/symlink
├── CLAUDE.md                  # @AGENTS.md + rzeczy specyficzne dla Claude
├── ARCHITECTURE.md            # domeny, warstwy, kierunek zależności
├── README.md                  # dla ludzi
├── init.sh / init.ps1         # bootstrap + start dev + smoke test
├── Makefile / justfile        # jednolite: setup, dev, test, lint, typecheck, check, e2e
├── docs/
│   ├── product/               # product.md, specs/<feature>.md
│   ├── design-docs/           # index.md, core-beliefs.md, ADR (decisions/NNNN-*.md)
│   ├── exec-plans/
│   │   ├── active/            # plan.md z checklistą + decision log
│   │   ├── completed/
│   │   └── tech-debt.md
│   ├── references/            # *-llms.txt zewnętrznych bibliotek
│   ├── generated/             # np. db-schema.md, openapi (generowane, nie edytować)
│   ├── QUALITY.md             # ocena domen/warstw
│   ├── SECURITY.md
│   └── RELIABILITY.md
├── features.json              # lista funkcji E2E, pole "passes": true/false (JSON, nie MD)
├── progress.md                # log sesji agentów (co zrobione, co dalej)
├── .claude/
│   ├── settings.json          # hooks (format po edycji, Stop -> testy), permissions.deny (.env)
│   ├── rules/*.md             # reguły per ścieżka (paths:)
│   ├── skills/<name>/SKILL.md # procedury: new-feature, new-endpoint, add-migration, release, verify-ui
│   └── agents/                # reviewer (read-only), test-writer, doc-gardener
├── .github/workflows/         # CI = te same komendy co `make check`
├── tools/
│   ├── lint-rules/            # własne reguły z komunikatami naprawy dla agenta
│   └── arch-tests/            # testy struktury (zakazane importy, warstwy)
└── src/ ...                   # zależne od stacku
```

### Zasady treści AGENTS.md / CLAUDE.md
- **Zawiera:** dokładne komendy (install, test całości i jednego pliku, lint, typecheck), pułapki, legacy wzorce do NIEkopiowania, decyzje zespołu spoza kodu, wszystko poprawiane 2× w przeszłości, wskaźniki do docs.
- **Nie zawiera:** opisu struktury plików (agent ją sam przeczyta), długich treści, CAPS/IMPORTANT.
- Test na każdą linijkę: czy agent znalazłby to sam w kodzie i czy by tam zajrzał? Jeśli tak, usuń.

### Mechaniczne egzekwowanie (per stack)
| Stack | Granice architektury | Lint / typy | Testy struktury |
|---|---|---|---|
| Angular / React | nx enforce-module-boundaries / eslint-plugin-boundaries, dependency-cruiser | TS strict, ESLint z custom rules | dependency-cruiser |
| Java (Spring) | moduły Maven/Gradle, Spring Modulith | Error Prone, Checkstyle, SpotBugs | ArchUnit |
| .NET | osobne projekty per warstwa, `InternalsVisibleTo` | nullable enable, analyzers, `TreatWarningsAsErrors` | NetArchTest / ArchUnitNET |
| Rust | workspace crates, widoczność `pub(crate)` | clippy pedantic `-D warnings`, `deny.toml` | cargo-deny, granice crate'ów |
| Python (LangGraph/DeepAgents) | pakiety + import-linter | ruff, mypy/pyright strict | import-linter contracts, evals |

Kluczowe: **komunikat błędu lint ma mówić agentowi, jak naprawić przyczynę** (np. „Nie importuj repo w UI; użyj serwisu z `domain/x/service`. Zobacz docs/design-docs/layers.md”).

### Warstwy domeny (wzorzec OpenAI, do adaptacji)
`Types → Config → Repo → Service → Runtime/API → UI`. Zależności idą tylko w przód. Sprawy przekrojowe (auth, telemetry, flags) wchodzą wyłącznie przez `providers`. Walidacja/parsowanie danych na granicy (Zod / Pydantic / FluentValidation / serde).

### Legibility (aplikacja czytelna dla agenta)
- Start aplikacji na worktree jedną komendą, porty konfigurowalne (równoległe worktree).
- Playwright / CDP + skill `verify-ui` (screenshot, DOM snapshot, „feature map” aplikacji).
- Strukturalne logi (JSON), OpenTelemetry, lokalny stack (np. docker compose: Postgres + Grafana LGTM), który agent może odpytać.
- Seed danych, fixtures, testcontainers.

## 3. Workflow, który template ma wspierać
1. **Spec:** skill/komenda „interview” → `docs/product/specs/<feature>.md`.
2. **Plan:** `docs/exec-plans/active/<feature>.md` z fazami i checklistą.
3. **Implementacja:** jedna funkcja na sesję, failing test first (bugi), commit po każdym kroku („save points”).
4. **Weryfikacja:** `make check` + E2E, dowód (komenda i jej output), `features.json` → `passes: true`.
5. **Review:** subagent reviewer (świeży kontekst) porównuje diff ze specem.
6. **Zamknięcie:** plan do `completed/`, wpis w `progress.md`, ADR jeśli zapadła decyzja.
7. **Gardening (cyklicznie):** aktualność docs, tech-debt, nowe lint rules z powtarzających się uwag review.

## 4. Specyfika projektów agentowych (LangGraph / DeepAgents)
- `agent.py` z fabryką (`create_deep_agent`), `tools/`, `subagents/` (prompt + narzędzia per moduł), `skills/<name>/SKILL.md`, `memories/AGENTS.md`, konfiguracja backendu/store/checkpointera w jednym module.
- Prompty jako pliki w repo (wersjonowane), nie stringi rozsiane po kodzie.
- **Evals jako testy:** dataset + `make eval`, LangSmith/tracing; eval to „pass/fail” dla agenta.
- Progi offloadingu/summaryzacji jako ustawienia; HITL (`interrupt_on`) dla narzędzi z efektami ubocznymi.

## 5. Otwarte decyzje do podjęcia
- Jeden monorepo-generator (np. Copier / cookiecutter / własny CLI) czy osobne repo per stack?
- Wspólna warstwa `agentic-core` (AGENTS.md, docs/, .claude/, skills) + nakładki per stack?
- Obsługa wielu agentów (Claude Code, Codex, Gemini, Cursor): AGENTS.md jako kanon, pozostałe pliki importują go lub są symlinkami.
- Monorepo full-stack (np. Angular + .NET + agent Python) czy oddzielne serwisy?

## Źródła
- Anthropic: [Effective harnesses for long-running agents](https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents), [Effective context engineering](https://www.anthropic.com/engineering/effective-context-engineering-for-ai-agents), [Claude Code best practices](https://code.claude.com/docs/en/best-practices), [Building effective agents](https://www.anthropic.com/research/building-effective-agents)
- OpenAI: [Harness engineering (R. Lopopolo, 2026-02)](https://openai.com/index/harness-engineering/)
- Google: [Conductor – context-driven development](https://developers.googleblog.com/conductor-introducing-context-driven-development-for-gemini-cli/), [Addy Osmani – How to write a good spec for AI agents](https://oreilly.com/radar/how-to-write-a-good-spec-for-ai-agents)
- LangChain: [Context Engineering: How Deep Agents Remember](https://www.langchain.com/blog/context-engineering-deep-agents-remember), [Deep Agents docs](https://docs.langchain.com/oss/python/deepagents/harness)
- Lauren Tan: [podsumowanie talku (teamday)](https://www.teamday.ai/ai/lauren-tan-spacexsi-grok-bot-11000-agent-prs-lint-rules), [Trust first, then parallel](https://redreamality.com/blog/lauren-tan-poteto-trust-before-parallel/), [transkrypt „All Code Is Slop”](https://sozai.app/transcript/all-code-is-slop-lauren-tan-spacexsi/index.md)
- Inne: [Factory – using linters to direct agents](https://www.factory.ai/using-linters-to-direct-agents), [GitHub Spec Kit](https://github.blog/ai-and-ml/github-copilot/spec-driven-development-with-ai-get-started-with-a-new-open-source-toolkit/)
