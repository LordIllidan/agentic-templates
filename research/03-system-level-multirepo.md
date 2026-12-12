# Research 03: poziom systemu — wiele repo, środowiska, bazy, E2E, microfrontendy, wiedza agentów

Data: 2026-12-11. Poprzednie: [01](01-agentic-template-research.md) (zasady), [02](02-quality-gates-tooling.md) (bramki jakości pojedynczego repo).

Założenia od użytkownika:
- System = wiele serwisów, **każdy w osobnym repo**, front i backend osobno.
- Aplikacja-host (shell) osadza mikrofronty: **Native Federation** (Angular) / **Module Federation** (webpack/rspack, React).
- **API Gateway**, serwisy podzielone per obszar (domenę).
- Procesy biznesowe przechodzą przez wiele serwisów.

## 0. Problem w jednym zdaniu

Jakość pojedynczego repo nie gwarantuje jakości systemu. Agent w jednym repo widzi tylko swoją część procesu. Benchmark WideSWE (IX 2026) pokazuje, że agenci rozwiązują tylko **11–43% zadań wymagających zmian w wielu repo**. Badanie ETH Zurich (II 2026): prozatorskie pliki kontekstowe **nie dają agentom skutecznego obrazu** całości.

Wniosek: wiedza systemowa musi być **ustrukturyzowana, odpytywalna i mechanicznie weryfikowana** (kontrakty, katalog, trace'y), a nie tylko opisana prozą. Zmiany między repo trzeba projektować tak, żeby były **rzadkie i sekwencyjne** (contract-first, expand/contract).

## 1. Mapa repozytoriów (propozycja)

```
platform-template/        # Copier: templaty per stack + wspólny rdzeń agentowy (to repo)
shared-configs/           # wersjonowane paczki: eslint-config, Directory.Build.props (MSBuild SDK),
                          # gradle convention plugin, ruff/pyright config, renovate preset, reusable CI
system-<nazwa>/           # HUB SYSTEMU: architektura, procesy, katalog, kontrakty (indeks), plany cross-repo
env-gitops/               # stan środowisk (Argo CD / Flux): dev, stage, prod, ephemeral
e2e-system/               # Playwright: podróże użytkownika per proces biznesowy
design-system/            # komponenty UI + tokeny, paczka npm
shell-app/                # host mikrofrontendów
mfe-<domena>/             # remote'y (osobne repo)
svc-<domena>/             # serwisy backend (Java / .NET / Rust / Python)
gateway/                  # konfiguracja API GW (routing, auth, rate limit) jako kod
```

### Repo-hub systemu (`system-<nazwa>`): najważniejszy element dla agentów
```
AGENTS.md                      # mapa systemu (~100 linii) + jak pracować cross-repo
workspace.yaml                 # manifest: lista repo, URL, ścieżki, właściciele, stack
architecture/
  c4/                          # Structurizr DSL lub LikeC4: system → kontenery → komponenty
  context-map.md               # DDD: bounded contexts, relacje (customer/supplier, ACL, published language)
  decisions/                   # ADR na poziomie systemu
domain/
  glossary.md                  # ubiquitous language (PL/EN), nazwy pól i zdarzeń
  processes/
    <proces>.md                # krok → serwis → endpoint/zdarzenie → dane; diagram sekwencji (mermaid)
    <proces>.bpmn              # opcjonalnie
catalog/                       # zbierane automatycznie z catalog-info.yaml każdego repo (Backstage)
contracts/
  index.md                     # gdzie są OpenAPI/AsyncAPI każdego serwisu + wersje
  events/                      # EventCatalog: zdarzenia, producenci, konsumenci
exec-plans/
  active/<zmiana>.md           # plan zmiany cross-repo: kolejność, PR-y per repo, status
.claude/skills/
  system-context/SKILL.md      # jak znaleźć: proces, właściciela, kontrakt, trace
  cross-repo-change/SKILL.md   # procedura expand → provider → consumers → contract
```

Każde repo serwisu ma w `AGENTS.md` sekcję „Kontekst systemu”: link do huba, nazwę swojej domeny, listę procesów, w których bierze udział, sąsiadów (upstream/downstream).

## 2. Jak agent zdobywa wiedzę o całym procesie biznesowym

Wiedza w 4 warstwach, od najbardziej wiarygodnej:

| Warstwa | Źródło | Dlaczego wiarygodne | Jak agent korzysta |
|---|---|---|---|
| **Kontrakty** | OpenAPI / AsyncAPI / Pact, **generowane klienty** jako zależności | kompilator / testy pilnują zgodności | czyta typy klienta innego serwisu w swoim repo |
| **Katalog** | `catalog-info.yaml` w każdym repo → Backstage | generowany, walidowany w CI | MCP Backstage / plik w hubie: kto jest właścicielem, jakie API, zależności |
| **Trace'y runtime** | OpenTelemetry → Tempo/Jaeger | pokazują *rzeczywisty* przebieg procesu | zapytanie TraceQL: „jak przebiega checkout” |
| **Opis procesów** | `domain/processes/*.md` w hubie | proza, może się zestarzeć | punkt startu, kontekst biznesowy, „dlaczego” |

**Anty-dryf:** nocny job porównuje udokumentowane przebiegi procesów (serwis → serwis) z grafem z trace'ów i katalogu. Rozbieżność → issue/PR od agenta „gardener”.

### Mechanika dostarczenia kontekstu
1. **Workspace multi-repo:** skrypt `ws sync` klonuje repo z `workspace.yaml` obok siebie. Agent otwiera repo serwisu i dodaje hub + sąsiadów jako dodatkowe katalogi (Claude Code `--add-dir`, Cursor multi-root). Dobre dla zmian cross-repo.
2. **MCP context layer:** code search na całą organizację (GitHub code search / Sourcegraph MCP), Backstage, observability (Grafana/Tempo MCP, Aspire dashboard MCP). Dobre do pytań bez klonowania.
3. **Skill `system-context`** w każdym repo (dostarczany z templatu): instrukcja, gdzie szukać i w jakiej kolejności (kontrakt → katalog → trace → opis procesu).
4. **Generowane wiki** (DeepWiki/OpenWiki) jako uzupełnienie, nie źródło prawdy.

### Zmiany obejmujące wiele repo
- Plan w `system-*/exec-plans/active/` z kolejnością i linkami do PR-ów.
- Kolejność **expand/contract**: (1) kontrakt rozszerzony wstecznie zgodnie → (2) provider wdraża → (3) konsumenci migrują → (4) usunięcie starego pola/endpointu. Żaden krok nie wymaga jednoczesnego deployu.
- `oasdiff` / `can-i-deploy` blokują krok, który łamie zgodność.
- Agent-orkiestrator (lub człowiek) prowadzi plan, agenci per repo realizują swoje PR-y.

## 3. Uruchamianie aplikacji podczas pracy agenta (inner loop)

Trzy poziomy, każdy repo z templatu obsługuje poziom 1 i 2 od razu:

| Poziom | Co działa lokalnie | Sąsiedzi | Narzędzia |
|---|---|---|---|
| **1. Serwis izolowany** | serwis + jego infra (DB, broker, cache) | **mocki z kontraktów** | Testcontainers / docker compose, **Microcks** (mocki z OpenAPI/AsyncAPI, także Kafka), WireMock, Prism |
| **2. Kompozycja lokalna** | kilka serwisów z obszaru + shell + remote | reszta: mocki lub wspólny dev | **Aspire** (AppHost polyglot: .NET, Java, Python, Node, Go, Rust; dashboard z **MCP** dla agentów: logi, trace'y, zasoby), alternatywnie docker compose / Tilt |
| **3. Hybryda z klastrem** | tylko zmieniany serwis | reszta w klastrze dev | **mirrord** (proces lokalny podpięty do klastra), **Signadot** (sandboxy z routingiem po nagłówku; MCP dla agentów) |

### Izolacja równoległych agentów (worktree)
- Porty dynamiczne (`PORT_OFFSET` z hasha worktree), `COMPOSE_PROJECT_NAME=<worktree>`, osobna baza per worktree.
- `init.sh`/`just dev` drukuje URL-e, które agent ma odwiedzić, i komendę smoke testu.
- Lokalny IdP (**Keycloak** w kontenerze) z użytkownikami testowymi per rola; skrypt wydający token dla agenta.
- Observability lokalnie: OTel → Aspire dashboard albo `grafana/otel-lgtm` w jednym kontenerze.

### Microfrontendy lokalnie
- Shell ładuje remote'y z **manifestu** (`federation.manifest.json`). Template dostarcza **override manifestu** (plik lokalny / parametr URL / localStorage): jeden remote z `localhost`, reszta z dev/stage.
- Pracując nad remote'em, agent nie musi budować całego shella: uruchamia remote samodzielnie (tryb standalone) + w shellu z overridem.

## 4. Bazy danych: tymczasowe i stałe

### Tymczasowe
| Zastosowanie | Rozwiązanie |
|---|---|
| Testy integracyjne | **Testcontainers** (Postgres, SQL Server, Mongo, Kafka, Redis) + migracje uruchamiane przed testami; szablon bazy (`CREATE DATABASE ... TEMPLATE`) dla szybkości |
| Praca agenta (worktree) | baza w compose per worktree, seed z kodu (`just db-reset`) |
| Środowisko per PR | **branching bazy**: Neon / Supabase / Databricks Lakebase (copy-on-write, kasowane po zamknięciu PR) lub self-host: **CloudNativePG** w namespace PR + seed |
| Dane realistyczne | kopia z produkcji **tylko zanonimizowana** (Greenmask / Neosync / pg_anonymizer), nigdy surowe PII |

### Stałe (dev / stage / prod)
- Migracje **wyłącznie przez pipeline**: Flyway/Liquibase (Java), EF Core migration bundles (.NET), sqlx/refinery (Rust), Alembic (Python); alternatywnie **Atlas** (deklaratywnie, wiele języków).
- **Lint migracji** w L2: **squawk** (Postgres: blokujące locki, niebezpieczne operacje), Atlas lint.
- Zero-downtime: **expand/contract** także na schemacie (dodaj kolumnę → dual write → backfill → przełącz odczyt → usuń).
- Agent: `permissions.deny` na zapis do baz współdzielonych; dostęp read-only do repliki dev/stage z danymi zanonimizowanymi; hook blokujący edycję już zastosowanych migracji.
- Dane testowe na środowiskach stałych: **testowe tenanty** zakładane przez API (nie SQL), idempotentne fixtures.

## 5. Środowiska i CI/CD

```
lokalnie/worktree → ephemeral per PR → dev (main, ciągły deploy) → stage (prod-like) → prod
```

- **GitOps**: `env-gitops` (Argo CD / Flux; Helm/Kustomize). Promocja = PR zmieniający wersję obrazu w repo środowiska (audyt, rollback = revert).
- **Każde repo serwisu publikuje** (z reusable workflow): podpisany obraz + SBOM, chart/kustomize, OpenAPI/AsyncAPI do rejestru, kontrakty Pact do brokera, (MFE) bundle + wpis do manifestu.
- **Ephemeral per PR**, dwie opcje:
  - pełny namespace/vcluster per PR (prosto, drogo przy wielu serwisach),
  - **sandbox z routingiem** (Signadot-style): wdraża tylko zmieniony serwis, reszta współdzielona z dev; ruch testowy z nagłówkiem idzie do wersji z PR. Skaluje się na wiele agentów naraz.
- **Feature flags** (**OpenFeature** + Unleash / Flagsmith / flagd): oddzielają deploy od release. Przy wielu repo to podstawa bezpiecznego wdrażania niedokończonych procesów.
- Progressive delivery: **Argo Rollouts** (canary + analiza metryk).

## 6. Testy w CI na poziomie systemu (piramida wielorepo)

| Poziom | Gdzie | Co | Bramka |
|---|---|---|---|
| Unit + integracja | repo serwisu, PR | Testcontainers | L2 |
| **Component** | repo serwisu, PR | serwis w całości, sąsiedzi z Microcks | L2 |
| **Kontrakt** | repo serwisu, PR | **Pact** (consumer-driven, broker + `can-i-deploy`) lub **Specmatic** (OpenAPI jako wykonywalny kontrakt); **oasdiff** breaking changes vs rejestr; AsyncAPI/Pact message dla zdarzeń | L2 + przed deployem |
| **E2E dotknięte** | ephemeral env PR | tylko podróże otagowane domeną serwisu (`@domain:orders`) | L2 (opcjonalnie blokujące) |
| **E2E systemowe** | `e2e-system` po deployu na dev/stage | wszystkie procesy krytyczne, Playwright | blokuje promocję na stage/prod |
| Smoke + synthetic | prod | Playwright checks (Checkly / Grafana Synthetic Monitoring) | alerty, auto-rollback |

Zasady:
- E2E **mało i tylko krytyczne ścieżki**. Kompatybilność zapewniają kontrakty, nie E2E.
- `e2e-system` uruchamiany przez `repository_dispatch` po deployu; wynik wraca jako status/komentarz do PR-a, który wywołał deploy.
- Testy E2E zorganizowane **per proces biznesowy** (te same nazwy co `domain/processes/*.md`). Agent od razu widzi, który proces zepsuł.
- Trace ID z testu E2E w raporcie: agent przechodzi od nieudanego testu do trace'u w Tempo.

### Microfrontendy: jakość przy osobnych repo
- **Kontrakt remote'a:** eksponowane moduły i ich propsy/inputy/eventy jako typy. MF 2.0 generuje `d.ts` remote'ów; dla Native Federation: paczka typów publikowana przez remote. Breaking change w eksponowanym API = major.
- **Shared deps:** `singleton: true, strictVersion: true` dla Angular/React/rxjs. Skrypt w CI remote'a sprawdza zgodność z wersjami shella na dev/prod (macierz).
- **Test integracji w shellu:** PR remote'a → shell z overridem manifestu (ten remote z PR, reszta z dev) → Playwright smoke ścieżek tej domeny.
- **Odporność:** shell ma fallback UI, gdy remote nie załaduje się. Test w CI symuluje niedostępny remote.
- **Design system** jako paczka + lint zakazujący własnych podstawowych komponentów w remote'ach.
- Uwaga: Nx usuwa generatory Angular Module Federation w v24 i kieruje na Native Federation. Dla Angulara domyślnie Native Federation; dla Reacta Module Federation 2.0 (rspack).

### API Gateway
- Konfiguracja jako kod w repo `gateway` (routing, auth, rate limit, CORS). Lint + test kontraktowy: każda trasa wskazuje istniejący endpoint z rejestru OpenAPI.
- Testy E2E zawsze przez gateway (jak produkcja), testy component z pominięciem gateway.

## 7. Jakość przy wielu małych repo (governance)

1. **Template z aktualizacjami:** **Copier** (`copier update`) wprowadza poprawki templatu do istniejących repo jako PR (3-way merge). To główny argument za Copierem zamiast jednorazowego scaffoldingu. Backstage Software Templates mogą wywoływać Copier przy tworzeniu.
2. **Współdzielone konfiguracje jako wersjonowane paczki** (`shared-configs`), aktualizowane przez **Renovate** (preset organizacji).
3. **Centralne reusable workflows** (`org/.github`) + **rulesets / required workflows** na poziomie organizacji: każde repo musi przejść te same bramki, nie da się ich usunąć lokalnie.
4. **Scorecard zgodności** per repo (Backstage Tech Insights / Soundcheck, OpsLevel, Cortex lub własny skrypt): wersja templatu, AGENTS.md, bramki CI, coverage, przypięte akcje, właściciel.
5. **Agenci organizacyjni:** gardening cross-repo (rozjazd templatu, nieaktualne kontrakty w hubie, martwe flagi).
6. **Metryki:** DORA per serwis + revert rate PR-ów agentów (miara zaufania, Lauren Tan: ok. 0,5%).

## 8. Uwaga o monorepo

> **Decyzja (2026-12-11): monorepo odrzucone.** Zamiast niego repo systemowe nadrzędne z submodułami, zob. [04-system-wrapper-repo.md](04-system-wrapper-repo.md).

Wszystkie źródła z [01](01-agentic-template-research.md) (OpenAI, Lauren Tan) pracują w **monorepo**. Agentom jest tam najłatwiej: atomowe zmiany, jeden graf zależności, jeden `check`. Przy polyrepo (decyzja użytkownika) kompensujemy to hubem systemu, workspace'em, kontraktami i generowanymi klientami. Wariant pośredni do rozważenia: **repo per domena** (front-remote + serwisy jednej domeny razem), żeby zmiany w obrębie domeny były atomowe, a cross-repo tylko między domenami.

## 9. Otwarte decyzje
- Polyrepo czyste czy repo per domena?
- Pact (consumer-driven, broker) czy Specmatic (OpenAPI-first)? Oba wymagają rejestru kontraktów.
- Ephemeral env: namespace per PR czy sandbox z routingiem (Signadot, płatny / własny na Istio)?
- Lokalna kompozycja: Aspire (mocny przy .NET, polyglot, MCP) czy docker compose + Tilt?
- Backstage (ciężki w utrzymaniu) czy lżejszy katalog w hubie + MCP?
- Branching baz: chmura (Neon) czy self-host (CloudNativePG)?
- Platforma CI: GitHub (rulesets, reusable workflows, attestations) czy inna?

## Źródła
- Cross-repo dla agentów: [DEV: AI coding agents need cross-repo context](https://dev.to/danielwe/ai-coding-agents-need-cross-repo-context-the-teams-running-them-at-scale-are-already-building-it-ek0), [You don't need a virtual monorepo, you need a graph](https://dev.to/danielwe/you-dont-need-a-virtual-monorepo-you-need-a-graph-3fo2), [Qodo: cross-repo context](https://www.qodo.ai/glossary/what-is-cross-repo-context-for-coding-agents/), [Unblocked: context across hundreds of repos](https://getunblocked.com/blog/context-engineering-across-hundreds-of-repos/), [Augment: cross-repo workflows](https://www.augmentcode.com/guides/cross-repository-dev-5-ai-workflows-vs-manual-coordination)
- Ephemeral / sandboxy: [The New Stack: environment virtualization for agents](https://thenewstack.io/enabling-autonomous-agents-with-environment-virtualization/), [Signadot: agentic development](https://www.signadot.com/solutions/agentic-development/), [Signadot vs mirrord](https://signadot.com/comparison/mirrord)
- Aspire: [Aspire polyglot](https://devblogs.microsoft.com/aspire/aspirepolyglot/), [Aspire 13](https://devblogs.microsoft.com/aspire/aspire13/), [Aspire FAQ](https://aspire.dev/get-started/faq/), [InfoQ Aspire 13.1](https://www.infoq.com/news/2026/01/dotnet-aspire-13-1-release)
- Microfrontendy: [Native Federation (npm)](https://npmjs.com/package/@angular-architects/native-federation), [Angular Architects: Native Federation just got better](https://www.angulararchitects.io/en/?p=30898), [Nx: Angular micro frontends](https://nx.dev/docs/kb/angular-micro-frontends)
- Kontrakty: [Pact](https://pact.io/), [Pact FAQ](https://docs.pact.io/faq), [Microsoft ISE: Pact](https://devblogs.microsoft.com/ise/pact-contract-testing-because-not-everything-needs-full-integration-tests/), [Microcks i Pact](https://medium.com/@lbroudoux/microcks-and-pact-for-api-contract-testing-3e0e7d4516ca), [Specmatic vs PactFlow](https://www.trustradius.com/compare-products/specmatic-vs-pactflow)
- Bazy: [Neon: branch per PR vs staging](https://neon.com/guides/branch-per-pr-vs-staging-database), [Supabase: preview DB per PR](https://supabase.com/kb/faqs/branching/preview-database-per-pr), [Databricks: branching databases for coding agents](https://www.databricks.com/en/blog/lakebase-and-agentic-sdlc-branching-databases-coding-agents), [DEV: database branching 2026 guide](https://dev.to/pockit_tools/database-branching-git-like-workflows-for-your-postgres-database-the-complete-2026-guide-2p7i)
