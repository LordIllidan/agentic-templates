# 07 — Review zmian pisanych przez AI: materiały dla człowieka

Źródło: „How to review AI-generated code (6-Step Guide)”, Google Cloud Tech, YK Sugi
(<https://www.youtube.com/watch?v=otF2zoef_b4>), na podstawie streszczenia dostarczonego przez użytkownika.
Skill Google: `repo-walkthrough` w GoogleCloudPlatform/devrel-demos (`agents/repo-walkthrough`).
Uzupełnia [06](06-agent-harness-fake-green.md): 06 rozstrzyga, czy zmiana przechodzi bramki; 07 — jak człowiek
ma zrozumieć zmianę, której nie da się przeczytać linia po linii.

## Problem

Agent generuje więcej kodu, niż reviewer zdąży przeczytać. Pierwszy krok to zakwestionowanie rozmiaru
(czy wszystko potrzebne, czy prościej, czy da się podzielić). Gdy duża zmiana jest uzasadniona — patrzeć na nią
z kilku niezależnych perspektyw.

## 6 etapów z filmu i realizacja w templatach

| Etap | Film | Realizacja (wszystkie 4 templaty) | Deterministyczne? |
|---|---|---|---|
| 0 | Zakwestionuj rozmiar | `just review-pack` zaczyna od tego pytania; limit `MAX_CHANGED_LINES` w polityce (06/R03) | tak (limit) |
| 1 | One-shot AI review | reviewer uruchamia `/code-review` lub bota review; wynik to podpowiedzi | nie |
| 2 | Interactive review | skill `review-pr`: jedno zdanie na plik, potem pogłębienia z dowodami `plik:linia`, tylko odczyt | nie |
| 3 | Testing review (TESTING.md) | sekcja `## Testing` w opisie PR: każdy plik testów i zachowanie, które sprawdza, macierz wymaganie × poziom testu, luki | tak: `check-pr-description.sh` |
| 4 | Repo walkthrough | `scripts/review-pack.sh`: lista „review first”, mapa zmiany Mermaid wg warstw, tabela plików, warstwy bez zmian w testach; CI publikuje jako komentarz PR | tak (z gita, bez LLM) |
| 5 | Visual QA | angular-mf: `e2e/visual.spec.ts` — każda strona w 320/768/1440 px, blokuje poziomy scroll (WCAG 1.4.10) i nachodzące na siebie kontrolki; zrzuty w raporcie Playwright, agent je ogląda (skill `prepare-pr`) | tak (reflow, overlap); ocena zrzutów nie |
| 6 | Audio review | pominięte świadomie: mała wartość dla review kodu | — |

## Decyzje projektowe

- **Autor przygotowuje materiały dla reviewera.** Skill `prepare-pr`: bramki → pytanie o rozmiar → self-review
  per plik → opis PR (`## Why`, `## Changes`, `## Testing`, `## Risks`) → `just pr-description` → `gh pr create`.
  CI (`change-review.yml`) sprawdza, że każdy zmieniony plik, test i plik „review first” jest opisany. Wyjątek dla
  PR pisanego przez człowieka: etykieta `approved:description`.
- **Mapa zmiany generowana deterministycznie, nie przez LLM.** Krawędź A → B = plik A wymienia nazwę pliku B
  (heurystyka tekstowa, tania i powtarzalna; opisana jako „do weryfikacji”). Warstwy z konfiguracji
  `REVIEW_LAYERS` (odpowiadają testom architektury danego stacka). Kolory: zielony dodany, niebieski zmieniony,
  czerwony usunięty, gruba ramka = review first.
- **Ryzyko niezależne od rozmiaru diffu.** Ranking Google sortuje po liczbie zmienionych linii i bierze
  maksymalnie 24 pliki — jednolinijkowa zmiana w autoryzacji może wypaść. Tu ścieżki z `RISK_PATTERN` (auth,
  migracje, kontrakty, deployment), konfiguracja bramek i manifesty zależności są zawsze na górze i muszą być
  wyjaśnione w `## Risks`.
- **Bez lokalnego hooka pre-push ze „świeżością” raportu.** Manifest SHA generowany lokalnie może przepisać agent
  z pełnym dostępem (przyznaje to też propozycja w streszczeniu). CI generuje review pack z wypchniętych commitów,
  więc nie może być nieaktualny ani zmieniony ręcznie.
- **Brak LLM w CI.** Koszt, sekrety i niedeterminizm. LLM-owy walkthrough (np. skill Google) można wygenerować
  na żądanie przy bardzo dużych zmianach; jego strzałki traktować jako twierdzenia do sprawdzenia.
- **Zrzuty ekranu jako dowód, nie baseline pikselowy.** Baseline'y pikselowe są zależne od platformy i flaky
  (06/R06); deterministyczne są reflow i nakładanie się kontrolek, resztę ocenia agent/człowiek na zrzutach.

## Ograniczenia

- Krawędzie mapy to wzmianki nazw plików, nie analiza AST: mogą być fałszywe (wspólne nazwy) lub brakujące
  (Rust: moduły odwołują się typami, nie nazwami plików; nazwy krótsze niż 5 znaków i `mod`/`lib`/`index` są pomijane).
- Mapa rysuje maksymalnie 40 plików (`REVIEW_MAX_NODES`); tabela pokazuje wszystkie.
- Komentarz z review packiem nie jest publikowany dla PR z forków (token tylko do odczytu) — zostaje w job summary.
- Sprawdzenie opisu weryfikuje, że pliki są wymienione, nie że opis jest prawdziwy — to ocenia człowiek.
