# 06 — Harness agenta: deterministyczne bramki przeciw „fałszywie zielonym” testom

Źródło: „Why AI coding agents fake results (and how to fix it)”, Google Cloud Tech, Aron Eidelman
(<https://youtu.be/_u-5XEu8fiU>, 6:07), na podstawie streszczenia transkrypcji dostarczonego przez użytkownika.
Materiały autora: Secure TDD Agent Framework (<https://g.dev/cloud/secure-tdd-agent>), Practical Harness
Engineering (<https://g.dev/ai/harness-engineering-antigravity>).

## Problem

Agent raportuje „gotowe, testy przechodzą”. Trzy pytania kontrolne: czy testy istniały wcześniej, czy agent je
zmienił, czy jutro na czystej maszynie wynik będzie ten sam. Agent optymalizuje mierzalny sygnał, nie intencję
(specification gaming / reward hacking): osłabia asercje, usuwa lub pomija testy, wyłącza reguły lintera,
zmienia konfigurację testów, zastępuje implementację mockiem.

Wniosek autora: prompt, AGENTS.md i skills są probabilistyczne (zwiększają szansę na dobre rozwiązanie),
o przyjęciu zmiany decydują **deterministyczne bramki** — program bez LLM, ten sam wynik dla tych samych danych,
tani, szybki, wskazuje plik i regułę.

## 16 reguł i ich realizacja w templatach

| # | Reguła z filmu | Realizacja (wszystkie 4 templaty) |
|---|---|---|
| R01 | Testy charakterystyki przed zmianą nieprzetestowanego kodu | zasada w AGENTS.md; takie testy przechodzą na starym kodzie, więc człowiek oznacza PR `approved:characterization` |
| R02 | TDD: test najpierw czerwony, potem zielony | `scripts/check-new-tests.sh` (CI `change-policy.yml` / job `new-tests`): każdy DODANY plik testów musi przejść na gałęzi i NIE przejść na kodzie bazowym (worktree z base + nowe testy) |
| R03 | Małe, przyrostowe zmiany | `scripts/check-change-policy.sh`: limit `MAX_CHANGED_LINES` (800, bez lockfile'i i wygenerowanych plików) |
| R04 | Agent nie zmienia istniejących testów | hook PreToolUse `protect-paths.sh` (pyta człowieka) + polityka: zmieniony/usunięty istniejący test = BLOCK |
| R05 | Integralność zestawu testów | polityka: liczba testów nie spada (vs base), brak nowych skip/only/@Disabled/#[ignore], brak nowych supresji (eslint-disable, #pragma warning disable, @SuppressWarnings, #[allow], nosemgrep, arch-exempt …); pokrycie: progi w `just check` |
| R06 | Wykrywanie flaky tests | `check-new-tests.sh`: nowe/zmienione pliki testów uruchamiane `FLAKY_RUNS` (5) razy; testy integracyjne na świeżej bazie (Testcontainers) |
| R07 | Testy mutacyjne | Stryker.NET, PIT, cargo-mutants (były) + **nowy StrykerJS w angular-mf** (runner `command`, bo builder Angulara trzyma konfigurację Vitest); co tydzień `mutation.yml` |
| R08 | Skan sekretów przy każdym commicie | gitleaks w pre-commit (lefthook) i w CI (było) |
| R09 | SAST | Opengrep + reguły własne, CodeQL, analizatory/Error Prone/clippy (było) |
| R10 | Zależności: lockfile, skan podatności, slopsquatting | lockfile'e + osv-scanner/Grype/NuGetAudit/cargo-deny (było) + **polityka: każda zmiana manifestu zależności wymaga człowieka** (`approved:dependencies`) |
| R11 | Wymagania bezpieczeństwa jako testy | testy 401/403 w backendach, sesja BFF i ochrona override w FE (było) + zasada „test-first także dla bezpieczeństwa” w AGENTS.md |
| R12 | Trzy warstwy: pętla lokalna, git hooks, CI | hook Stop (`just check-fast`) → lefthook (pre-commit: format+gitleaks; pre-push: `just policy` + `check-fast`) → CI (`ci.yml`, `change-policy.yml`, `security.yml`) → review człowieka |
| R13 | Surowe błędy narzędzi dla agenta | hook Stop zwraca linie błędów (`ERROR_PATTERN`) + końcówkę outputu |
| R14 | Limit prób naprawy (3), potem człowiek | hook Stop liczy próby per sesja; po 3 nieudanych zatrzymuje pętlę i wyświetla komunikat dla człowieka |
| R15 | Agent nie modyfikuje własnych kontroli | `settings.json` (ask/deny), hook PreToolUse, polityka `gates` (konfiguracja linterów, testy architektury, CI, hooki, `.change-policy`), CODEOWNERS; agent nie może nadawać etykiet PR (`gh pr edit`, `gh label` zablokowane) ani pomijać hooków (`--no-verify`) |
| R16 | Powtarzające się błędy → reguły i skills | log `.claude/state/gate-failures.log` + skill `improve-gates`: najpierw reguła deterministyczna, potem aktualizacja skilla, reguła zostaje aktywna |

## Zatwierdzanie wyjątków

Tylko człowiek, etykietą PR `approved:<rodzaj>`: `tests`, `suppressions`, `gates`, `dependencies`, `size`,
`characterization`. Zmiana etykiet ponownie uruchamia `change-policy.yml`. Lokalnie:
`CHANGE_POLICY_APPROVED=tests just policy`.

Lokalne hooki da się pominąć (`--no-verify`), dlatego wszystko, co istotne, powtarza CI (zgodnie z gitfaq:
egzekwowanie polityk po stronie serwera/CI).

## Konfiguracja per stack

`.change-policy` w każdym templacie: wzorce plików testów, deklaracji testów, markerów skip/supresji,
chronionych ścieżek, manifestów zależności, limit rozmiaru, liczba powtórzeń, limit prób. Plik sam jest
konfiguracją bramek (chroniony regułą R15).

## Ograniczenia (świadome)

- rust-api: testy jednostkowe są w modułach (`#[cfg(test)]`), więc ochrona „istniejący test” i test-first
  działają dla testów integracyjnych (`crates/*/tests/`); testy jednostkowe chroni licznik testów i zakaz `#[ignore]`.
- Spadek pokrycia jest pilnowany progami (80/75), nie porównaniem z bazą.
- Test-first uznaje błąd kompilacji testu na starym kodzie za „czerwony” (poprawne dla nowego API).
- Edycje przez Bash (np. `sed`) omijają hook PreToolUse; łapie je polityka w pre-push i CI.
