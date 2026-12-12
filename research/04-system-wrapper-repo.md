# 04: repo systemowe nadrzędne (wrapper) — agent pracuje na całym systemie

Data: 2026-12-11. Decyzja użytkownika: **brak monorepo**. Każdy serwis, front i moduł ma osobne repo. Nad nimi **repo systemowe**, które je zbiera. Agent pracuje z poziomu tego repo na całym systemie. Rozwija [03](03-system-level-multirepo.md) (hub systemu).

## 1. Mechanizm zbierania repo: porównanie

| Opcja | Jak działa | Plus | Minus | Werdykt |
|---|---|---|---|---|
| **git submodules** | wrapper trzyma wskaźniki (SHA) do osobnych repo | natywny git; każde repo zostaje osobnym repo z własnymi PR; SHA = **zweryfikowana kombinacja wersji** | detached HEAD, trzeba pamiętać o `--recursive`, worktree wymaga inicjalizacji submodułów | **rekomendacja** + skrypty |
| **git subrepo** (ingydotnet) / **git subtree** | kod dzieci **kopiowany** do wrappera, `subrepo push/pull` synchronizuje | prosty checkout, zwykłe commity | **dwa źródła prawdy**: agent edytuje kopię we wrapperze, potem trzeba wypchnąć do repo serwisu; konflikty, rozjazd historii, łamie zasadę „każde repo osobno” | **odradzam** |
| **manifest + narzędzie** (Google `repo`, `mani`, `gita`, `vcstool`, `west`) | plik YAML z listą repo, narzędzie klonuje i wykonuje komendy na wszystkich | elastyczne branche, grupy repo, brak detached HEAD | brak przypiętych SHA w git (chyba że w manifeście), mniej znane agentom | alternatywa, gdy submoduły będą bolały |

**Rekomendacja: git submodules + `justfile` z komendami workspace + manifest grup w `workspace.yaml`.** Submoduły dają to, czego manifest nie daje: commit we wrapperze = konkretny zestaw wersji wszystkich repo, który CI systemowe może zweryfikować.

## 2. Struktura repo systemowego

```
system-<nazwa>/
├── AGENTS.md / CLAUDE.md        # mapa systemu, zasady pracy cross-repo (~100-150 linii)
├── workspace.yaml               # repo → ścieżka, domena, grupa, stack, właściciel
├── .gitmodules                  # generowany z workspace.yaml; branch = main
├── justfile                     # komendy workspace (niżej)
├── architecture/  domain/  contracts/  exec-plans/   # wiedza systemowa (z dokumentu 03)
├── compose/ lub apphost/        # kompozycja lokalna całego systemu (Aspire AppHost / docker compose)
├── e2e/                         # testy E2E per proces biznesowy (lub submoduł e2e-system)
├── .claude/
│   ├── settings.json            # hooki: Stop → just check-affected; deny push na main
│   ├── skills/                  # system-context, cross-repo-change, add-service, bump-system
│   └── agents/                  # orchestrator, reviewer-contracts, gardener
└── repos/
    ├── frontend/  shell-app/  mfe-orders/  mfe-payments/
    ├── services/  svc-orders/  svc-payments/  svc-identity/
    ├── platform/  gateway/  shared-configs/  design-system/
    └── ops/       env-gitops/
```

Każdy submoduł ma **własny** AGENTS.md/CLAUDE.md, `justfile` z `check` i `dev` (z templatu stacku). Claude Code i Codex ładują zagnieżdżone pliki instrukcji, gdy agent pracuje w danym podkatalogu, więc hierarchia działa naturalnie: system → repo → reguły per ścieżka.

## 3. Komendy workspace (`justfile` we wrapperze)

| Komenda | Działanie |
|---|---|
| `just init [grupa...]` | inicjalizuje tylko wybrane submoduły (np. `orders payments`), partial clone `--filter=blob:none` |
| `just sync` | `git submodule update --remote` dla wybranych; raport, które repo poszły do przodu |
| `just status` | tabela: repo, branch, ahead/behind, brudne pliki, otwarte PR |
| `just branch <nazwa> <repo...>` | ten sam branch w wybranych repo + wrapperze (wyjście z detached HEAD) |
| `just check-affected` | wykrywa zmienione submoduły i uruchamia ich `just check` + testy kontraktów sąsiadów |
| `just dev [grupa]` | uruchamia kompozycję lokalną (zmienione serwisy z kodu, reszta z obrazów dev / mocki) |
| `just pr <nazwa>` | otwiera PR w każdym zmienionym repo + PR we wrapperze, linkuje je (wspólny `Change-Id`) |
| `just wt <nazwa>` | worktree wrappera + inicjalizacja submodułów ze współdzielonym object store (`--reference`), osobne porty/bazy |

Agent dostaje te komendy w AGENTS.md wrappera. Nie musi znać git submodule na pamięć.

## 4. Przepływ zmiany cross-repo (kluczowe)

**Weryfikacja atomowa, merge sekwencyjny.**

1. Plan w `exec-plans/active/<zmiana>.md`: repo, kolejność (expand → provider → consumers → contract), kryteria.
2. `just branch feat/x svc-orders mfe-orders shell-app`: branche w repo serwisów i we wrapperze.
3. Agent koduje w każdym repo osobno, commituje w każdym repo osobno.
4. **PR wrappera** wskazuje submodułami na SHA z branchy feature. **CI wrappera składa system z tej kombinacji** i uruchamia: build, testy kontraktów, E2E dotkniętych procesów. To jedyne miejsce, gdzie zmiana cross-repo jest testowana jako całość przed merge.
5. Merge PR-ów w repo serwisów w kolejności z planu. Każdy przechodzi swoje bramki L2 + `can-i-deploy`, więc każdy krok jest samodzielnie bezpieczny.
6. Wrapper aktualizuje wskaźniki na SHA z `main` → CI systemowe → merge. `main` wrappera = **ostatnia zweryfikowana kombinacja systemu**.

## 5. CI repo systemowego

- **Bot aktualizacji wskaźników** (Renovate ma manager `git-submodules`, albo własny workflow na `repository_dispatch` z repo serwisu): po każdym merge na `main` serwisu otwiera PR podbijający submoduł → E2E systemowe. Psujący PR zatrzymuje się tutaj, zanim trafi na stage.
- Tag wrappera = wersja systemu (release notes z PR-ów wszystkich repo).
- Deploy pozostaje **niezależny per serwis** (env-gitops). Wrapper nie deployuje, tylko weryfikuje i dokumentuje kombinacje. Opcjonalnie promocja na prod tylko kombinacji zielonych we wrapperze.
- Joby: `check-affected`, kontrakty (Pact `can-i-deploy` dla SHA z PR), kompozycja + E2E, lint dokumentacji systemowej (linki, zgodność `workspace.yaml` ↔ `.gitmodules` ↔ katalog), zizmor.

## 6. Pułapki submodułów i zabezpieczenia

| Pułapka | Zabezpieczenie |
|---|---|
| Agent commituje w detached HEAD i traci pracę | hook: `just branch` przed edycją; Stop hook ostrzega o commitach poza branchem |
| Commit wrappera wskazuje na SHA niewypchnięty do remote | `git push --recurse-submodules=check` (config `push.recurseSubmodules=check`), check w CI |
| Zapomniane `--recursive` | `submodule.recurse=true` w konfiguracji ustawianej przez `just init` |
| Worktree bez submodułów | tylko przez `just wt` |
| Za dużo kodu w kontekście (grep po całym systemie) | `just init` tylko z potrzebnymi grupami; `.ignore` dla build/vendor; skill `system-context` mówi, gdzie szukać najpierw |
| Agent zmienia repo, którego nie powinien | `permissions` per ścieżka, lista repo w planie zmiany, reviewer sprawdza zakres |
| Push na `main` repo serwisu | `permissions.deny` na `git push * main`, branch protection w każdym repo |

## 6a. Inne koncepcje (alternatywy i uzupełnienia)

| # | Koncepcja | Istota | Kiedy | Relacja do wrappera |
|---|---|---|---|---|
| A | **Wrapper + submoduły** | jeden checkout systemu, SHA = zweryfikowany zestaw | codzienna praca, zmiany cross-repo | baza |
| B | **Workspace z manifestu** (`repo`, `mani`, `gita`, `west`) | YAML z listą repo, snapshot SHA opcjonalnie (`repo manifest -r`) | gdy submoduły bolą (wiele branchy, dużo repo) | zamiennik mechanizmu A |
| C | **Tylko warstwa kontekstu (bez checkoutu)** | agent w jednym repo, system przez MCP: code search (GitHub/Sourcegraph), katalog (Backstage), trace'y, docs | 80% zadań dotyczy jednego repo | uzupełnienie: tańsze w tokenach |
| D | **Orkiestrator + agenci per repo** | agent-lider w hubie trzyma plan, odpala agentów (lokalnie lub w chmurze) w każdym repo, każdy robi swój PR z minimalnymi uprawnieniami | duże zmiany na wiele repo, równoległość | warstwa nad A |
| E | **Kontrakty jako centrum** (API-first registry) | zmiana zaczyna się w rejestrze kontraktów (OpenAPI/AsyncAPI/proto, Buf), generatory otwierają PR-y z klientami do konsumentów | gdy cross-repo dotyczy głównie API | uzupełnienie: zmniejsza potrzebę pracy cross-repo |
| F | **Graf wiedzy kodu** (SCIP/Sourcegraph, Glean, graphify) | indeks symboli i zależności między repo, zapytania „kto woła ten endpoint” | analiza wpływu, onboarding agenta | uzupełnienie C |
| G | **Batch changes** (OpenRewrite/Moderne, Sourcegraph Batch Changes, multi-gitter, turbolift) | deterministyczna zmiana mechaniczna na N repo naraz, PR w każdym | migracje frameworków, aktualizacje templatu, poprawki bezpieczeństwa | uzupełnienie: przepisy zamiast agenta tam, gdzie się da |
| H | **Cloud dev environments** (Codespaces, Coder, Ona/Gitpod, Daytona, devcontainers) | gotowe, uruchomione środowisko systemu dla agenta w sandboxie | agenci w tle / w chmurze, izolacja | środowisko wykonawcze dla A/D |
| I | **Platforma IDP** (Backstage: katalog, golden paths, scorecards) | standardy i tworzenie repo jako produkt platformy | wiele zespołów, dziesiątki repo | governance dla całości |
| J | **Virtual monorepo / sync** (Josh, Copybara) | widok jednego repo nad wieloma lub synchronizacja | rzadko; złożone | odradzam, zbyt blisko monorepo |

**Rekomendowany zestaw:** A (praca) + C/F (kontekst bez checkoutu) + E (kontrakty zmniejszają cross-repo) + D (skala) + G (zmiany masowe) + H (agenci w chmurze), I gdy wzrośnie liczba zespołów.

## 7. Co to zmienia w templatach

- **Template wrappera systemu** (nowy, osobny): struktura z pkt 2, justfile, skille, CI z pkt 5, kompozycja lokalna.
- **Każdy template stacku** musi mieć interfejs wymagany przez wrapper: `just check`, `just dev`, `just test-contract`, `catalog-info.yaml`, eksport kontraktu (OpenAPI/AsyncAPI/typy MFE), healthcheck, OTel, konfigurowalne porty.
- Skill `add-service` we wrapperze: tworzy repo z templatu (Copier), dopina submoduł, wpis w `workspace.yaml`, katalogu i kompozycji.
