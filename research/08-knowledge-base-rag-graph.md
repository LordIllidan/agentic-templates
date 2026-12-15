# 08 — Template bazy wiedzy: RAG + graf wiedzy na PostgreSQL (pgvector + Apache AGE) z ontologią

Status: **zaakceptowane i zbudowane** (2026-12-14): template `templates/knowledge-base`
(repo template-knowledge-base). Nowy template `knowledge-base` obok angular-mf, dotnet-api,
java-api, rust-api. Cel: repo generowane dla agentów, które buduje i utrzymuje bazę wiedzy z konfigurowalnym
zasilaniem i aktualizacją danych, z wyszukiwaniem pełnotekstowym, wektorowym i grafowym w jednej bazie.

## Stan technologii (grudzień 2026)

| Element | Stan | Wniosek |
|---|---|---|
| pgvector | `vector`, `halfvec` (do 4000 wymiarów w indeksie), HNSW/IVFFlat, iteracyjne skany indeksu od 0.8 (filtrowanie bez utraty wyników) | wektory + filtry metadanych w SQL |
| Apache AGE | 1.8.0 dla PostgreSQL 18 (sierpień 2026); openCypher przez `cypher()`; Azure wspiera AGE na PG18 | graf w tej samej bazie, transakcje wspólne z resztą |
| SQL/PGQ (`GRAPH_TABLE`) | zacommitowane w PG19, **wycofane przed wydaniem** (wrzesień 2026) | dziś AGE albo rekurencyjne CTE; PGQ możliwe w przyszłości |
| Full-text | `tsvector` + `pg_trgm` + `unaccent` (PG nie ma wbudowanego słownika polskiego) | trzeci kanał wyszukiwania, dopasowanie etykiet encji |
| Ontologie w GraphRAG | ekstrakcja ograniczona ontologią + sprawdzanie typów trójek poprawia precyzję (OMD-GraphRAG, LREC26 KG-LLM) | ontologia steruje ekstrakcją, walidacją i rozszerzaniem zapytań |

## Pojęcia ontologiczne (to, czego template używa)

- **Ontologia (OWL)** — klasy (`Osoba`, `Organizacja`, `Produkt`, `Regulacja`), hierarchia klas (`rdfs:subClassOf`),
  właściwości obiektowe = typy relacji z dziedziną i zakresem (`zatrudnia: Organizacja → Osoba`), właściwości
  danych (atrybuty), cechy relacji (symetryczna, przechodnia, odwrotna — `zatrudnia` ↔ `pracujeDla`).
- **SKOS** — słowniki kontrolowane i taksonomie: `skos:Concept`, `prefLabel`/`altLabel` (synonimy, pl/en),
  `broader`/`narrower` (hierarchia pojęć), `related`, `definition`. Służy do normalizacji nazw (encja „PZU SA”,
  „PZU” → jedno pojęcie) i do rozszerzania zapytań o synonimy i pojęcia węższe.
- **SHACL** — kształty (shapes): ograniczenia danych grafu (kardynalność, wymagane atrybuty, typy, wzorce).
  Każdy fakt z LLM przechodzi przed zapisem kontrolę dziedziny i zakresu z OWL (`Ontology.check`);
  SHACL waliduje cały zapisany graf (reguły między faktami) i pokazuje naruszenia po zmianie ontologii.
- **Graf wiedzy** — instancje klas (encje) i relacje między nimi, każda z **proweniencją** (z którego fragmentu
  dokumentu pochodzi), co pozwala cytować źródła i wycofywać fakty, gdy dokument się zmieni.
- **Ontologia vs schemat grafu** — ontologia jest źródłem prawdy (pliki Turtle w gicie, review jak kod);
  etykiety wierzchołków i krawędzi AGE oraz tabele są z niej generowane, nie definiowane ręcznie.

## Proponowana architektura

```mermaid
flowchart LR
  subgraph Sources[Źródła: sources.yaml]
    FS[pliki / git] --> F
    WEB[HTTP / sitemap] --> F
    S3[S3 / blob] --> F
    DB[(baza / CDC, później)] --> F
  end
  F[fetch] --> N[normalizacja do Markdown + metadane]
  N --> H{hash treści}
  H -- bez zmian --> X[pomiń]
  H -- nowy/zmieniony --> C[chunking]
  C --> E[embedding]
  C --> XT[ekstrakcja encji/relacji<br/>ograniczona ontologią]
  XT --> V[kontrola: klasy, dziedzina, zakres]
  V -- odrzucone --> Q[kolejka do przeglądu]
  V --> R[rozpoznanie encji<br/>SKOS etykiety + trigram + wektor]
  R --> G[(PostgreSQL 18<br/>tabele: prawda<br/>AGE: projekcja grafu<br/>pgvector + tsvector)]
  E --> G
  G --> API[API wyszukiwania<br/>hybrid / graph / answer]
  G --> MCP[serwer MCP dla agentów]
```

### Model danych (PostgreSQL jako jedyna baza)

- **Tabele relacyjne są źródłem prawdy**: `source`, `document` (wersja = hash treści), `chunk` (hash, pozycja,
  `tsvector`), `embedding` (osobna tabela per przestrzeń: model + wymiar + wersja), `entity`, `relation`,
  `evidence` (relacja/encja ↔ chunk, pewność, wersja ekstraktora), `ontology_*` (załadowana ontologia).
- **AGE jako projekcja grafu**: wierzchołki/krawędzie z kluczem encji, aktualizowane w tej samej transakcji co
  tabele. Cypher do przejść wieloskokowych; odbudowa projekcji z tabel jednym poleceniem (`just graph-rebuild`).
  Uzasadnienie: migracje, backup i odtwarzanie AGE są słabsze niż zwykłych tabel; gdy SQL/PGQ wejdzie do
  PostgreSQL, zadziała na tych samych tabelach bez migracji danych.
- **Wektory**: `halfvec` + HNSW; osobne embeddingi chunków i encji (opis encji = etykiety + definicja + kontekst).
- **Uprawnienia**: grupy ACL na dokumentach, filtr w każdym zapytaniu zwracającym treść (także w grafie: relacja,
  ścieżka i nazwa encji widoczne tylko, gdy użytkownik widzi dowody). Row-Level Security to możliwe rozszerzenie.

### Zasilanie i aktualizacja (konfigurowalne)

- `sources.yaml`: konektor, harmonogram, parser, strategia chunkingu (nagłówki/rozmiar/nakładanie), przestrzeń
  embeddingów, profil ekstrakcji (podzbiór ontologii), ACL, retencja. Walidowany schematem w `just check`.
- **Przyrostowo**: hash dokumentu i chunków; zmieniony dokument → nowe embeddingi tylko dla zmienionych chunków;
  fakty liczą dowody — relacja znika, gdy znikną wszystkie chunki, które ją dowodziły. Usunięte źródła → tombstone.
- **Zmiana modelu embeddingów**: nowa przestrzeń budowana obok, przełączenie aliasu po zakończeniu (blue/green),
  bez przestoju wyszukiwania.
- **Zmiana ontologii**: migracja jak migracja schematu; raport wpływu (encje/relacje łamiące nowe kształty SHACL),
  ponowna ekstrakcja tylko dla dotkniętych typów.
- **Kolejka zadań w Postgresie** (`FOR UPDATE SKIP LOCKED`): etapy idempotentne, ponawianie, dead-letter,
  metryki; bez dodatkowej infrastruktury.

### Wyszukiwanie

- **Hybrid**: full-text + wektor, fuzja RRF, filtry metadanych i ACL, opcjonalny reranker.
- **Graph**: encje z pytania (etykiety SKOS + wektor encji) → k skoków w AGE po relacjach dozwolonych przez
  ontologię → chunki-dowody ścieżek → kontekst z cytatami.
- **Rozszerzanie zapytań**: synonimy (`altLabel`) i pojęcia węższe (`narrower`) z SKOS.
- **Answer (RAG)**: kontekst z cytatami (id chunka, URL źródła); odpowiedź bez cytatu jest odrzucana.
- **MCP**: narzędzia `search`, `expand_entity`, `path_between`, `answer` dla agentów.

## Bramki jakości specyficzne dla bazy wiedzy (obok standardowych z 02/06)

| Bramka | Co sprawdza | Deterministyczne w CI |
|---|---|---|
| Lint ontologii | Turtle parsuje się; każda klasa/relacja ma etykiety pl/en i definicję; dziedzina/zakres istnieją; brak cykli `subClassOf`; SHACL ontologii | tak |
| Walidacja `sources.yaml` | schemat, istniejące profile ekstrakcji i przestrzenie embeddingów | tak |
| Ewaluacja wyszukiwania | `eval/questions.yaml` (pytanie → oczekiwane dokumenty/encje): recall@k, MRR na korpusie testowym; progi w CI | tak — z deterministycznym fałszywym embedderem; prawdziwy model w zadaniu cyklicznym |
| Ewaluacja ekstrakcji | złote trójki: precyzja/pełność per typ relacji | nagrane odpowiedzi LLM w CI, na żywo cyklicznie |
| Testy architektury | warstwy (ontologia/domena, ingestion, retrieval, api, adaptery); wywołania LLM/embeddingów tylko przez porty | tak |
| Testy integracyjne | prawdziwy PostgreSQL 18 + pgvector + AGE (własny obraz w Testcontainers) | tak |
| Bezpieczeństwo | treść dokumentów to dane, nie instrukcje (prompt injection przy ekstrakcji): wynik LLM tylko przez schemat JSON + SHACL; PII tagowane; sekrety | tak (schemat), częściowo |

## Decyzje (2026-12-14)

| Pytanie | Decyzja |
|---|---|
| Język | Python 3.13 (FastAPI, psycopg 3, uv; bramki: ruff, mypy strict, deptry, pytest, mutmut) |
| Graf | tabele jako prawda + Apache AGE jako projekcja (`Entity {key}`, `Relation {key, type}`), `kb graph-rebuild` |
| Ontologia | OWL + SKOS + SHACL w Turtle (`ontology/core.ttl`, `concepts.ttl`, `shapes.ttl`) |
| Zakres v1 | API (hybrid / graph / paths / answer), worker zasilania, serwer MCP, ewaluacja w CI |

## Co wyszło przy budowie (fakty z testów na prawdziwej bazie)

- AGE 1.8 przyjmuje zapytanie Cypher tylko jako string w `$$ ... $$`; wartości przez mapę parametrów
  działają (psycopg przekazuje JSON), liczba skoków (`*1..N`) nie może być parametrem, `all()` w WHERE
  ma błąd (`size([... WHERE NOT ...]) = 0` działa), indeks GIN na `properties` jest używany przez MATCH.
- Nazwa grafu w AGE 1.8 musi mieć co najmniej 3 znaki.
- `websearch_to_tsquery` łączy słowa przez AND, więc pytania w języku naturalnym nie trafiały: zapytanie
  to OR fraz (`phraseto_tsquery`) z treściwych słów pytania (stop-words PL/EN w domenie) i synonimów SKOS.
- Pusta lista ze źródła (zła ścieżka, awaria) usuwała cały korpus: teraz konektor zgłasza błąd przy
  braku katalogu, a sync z zerem dokumentów niczego nie usuwa.
- Encje znane tylko z dokumentów z ACL wyciekały jako punkty startowe grafu: encje są filtrowane po
  widocznych dowodach (`visible_entities`).
- Modele (aktualne SDK): `messages.create` z `output_config.format` (JSON schema z enumami z ontologii),
  odpowiedzi przez `beta.messages.create` z `fallbacks="default"`; MCP SDK 2.x: `MCPServer` (dawny FastMCP).

## Rozbudowa po v1 (2026-12-15, `templates/knowledge-base/ROADMAP.md`)

Cztery etapy, każdy jako stackowany PR w repo szablonu (#2 konektory/formaty, #3 jakość, #4 graf, #5 produkcja,
#6 rozszerzenia). Najważniejsze decyzje i to, co wyszło przy budowie:

- **Jakość mierzona na prawdziwych modelach**: `eval-live.yml` (co tydzień, środowisko `eval`) ocenia odpowiedzi
  sędzią (poprawność, ugruntowanie) i liczy tokeny. CI dalej działa offline. Reranker (Claude albo API typu
  Cohere/Voyage/TEI) jest opcjonalny, a eval pokazuje wyniki z nim i bez niego. Kontekstowe chunki (contextual
  retrieval) mają prompt caching dokumentu, a wersja kontekstualizatora jest częścią skrótu dokumentu.
- **Graf pod kontrolą człowieka**:
  - rozwiązywanie encji (kandydaci z trigramów i embeddingów, aliasy, scalanie z logiem);
  - kurator (scope `kb.curate`), który nie może obejść ontologii: odrzucony fakt da się przyjąć dopiero wtedy,
    gdy ontologia na niego pozwala;
  - wersjonowanie ontologii (odcisk niezależny od namespace, `CHANGELOG.md` jako bramka, `kb ontology migrate`);
  - fakty w czasie (`kbs:temporal`, `as_of`);
  - pytania globalne ze streszczeń społeczności (Louvain). Streszczenie widzi tylko ten, kto może przeczytać
    dowód każdego faktu, który się w nim znajduje.
- **Produkcja**:
  - OpenTelemetry: spany wywołań LLM z tokenami, metryki kolejki, logi JSON z `trace_id`;
  - limity zapytań per wywołujący w Postgresie i audyt (zapytanie zapisywane jako hash);
  - kustomize z kubeconform;
  - ADR o hostingu AGE (Azure tak; RDS, Cloud SQL i AlloyDB nie);
  - test backup/restore. Wykrył błąd: po `pg_restore` katalog AGE wskazuje stary OID schematu grafu,
    a `kb graph-rebuild` teraz go naprawia.
- **Rozszerzenia**:
  - konektory Confluence, S3 i SharePoint;
  - webhooki z HMAC;
  - OCR skanów przez docling-serve po HTTP (bez torcha w obrazie);
  - multi-tenancy przez RLS. Test izolacji wykrył, że RLS nie działa dla superusera, nawet z `FORCE`.
    Dlatego aplikacja pracuje jako rola `kb_app` (`NOBYPASSRLS`), a przy `MULTI_TENANT` odmawia startu,
    gdy rola omija RLS.
- **Workflowy wygenerowanego repo w prawdziwym repo**: piaskownica `template-knowledge-base-sandbox` z gałęzią
  domyślną `candidate`. Render ląduje na `candidate`, PR do `main` uruchamia workflowy PR-owe, a `mutation`
  startuje przez `workflow_dispatch`. Automat `sandbox.yml` w repo szablonu (cotygodniowy) potrzebuje sekretu
  `SANDBOX_TOKEN`.
- **UI**: osobny wariant remote w `angular-mf` (decyzja właściciela), nie katalog `ui/` w szablonie bazy wiedzy.

## Źródła

- Apache AGE release notes: <https://age.apache.org/release-notes/>; EDB AGE 1.8.0:
  <https://www.enterprisedb.com/docs/pg_extensions/apache_age/rel_notes/apache_age_1.8.0_rel_notes/>
- Azure PostgreSQL, kwiecień 2026 (AGE na PG18):
  <https://learn.microsoft.com/en-us/azure/postgresql/release-notes-maintenance/2026-april>
- pgvector 0.8.0 (iteracyjne skany): <https://www.postgresql.org/about/news/pgvector-080-released-2952/>;
  0.7.0 (`halfvec`): <https://supabase.com/blog/pgvector-0-7-0>
- SQL/PGQ wycofane z PG19: <https://thebuild.com/blog/sqlpgq-in-postgresql-19-graph-queries-without-the-graph-database/>,
  <https://dev.to/bhavik168/postgresql-19-dropped-sqlpgq-graphrag-on-postgres-today-ag>
- pgvector + AGE razem: <https://techcommunity.microsoft.com/t5/microsoft-blog-for-postgresql/combining-pgvector-and-apache-age-knowledge-graph-semantic/ba-p/4508781>,
  <https://learn.microsoft.com/en-gb/azure/horizondb/ai/graph-rag>
- Ekstrakcja sterowana ontologią: OMD-GraphRAG <https://arxiv.org/html/2603.25152v3>,
  KG-LLM @ LREC26 <https://aclanthology.org/2026.kallm-1.pdf>
- SHACL + SKOS: <https://arxiv.org/pdf/2502.07944>
