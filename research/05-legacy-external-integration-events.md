# 05: systemy zewnętrzne i legacy, integracja, kolejki, eventy, katalog templatów

Data: 2026-12-11. Kontekst: [03](03-system-level-multirepo.md), [04](04-system-wrapper-repo.md).

Scenariusz przykładowy: **system dla spółdzielni mieszkaniowej**. Mieszkaniec zgłasza szkodę w naszej aplikacji, ale **obsługa szkód odbywa się w zewnętrznym systemie** (cudzym albo starym, którego nie zmieniamy). Nasz system realizuje tylko część przypadku użycia.

## 1. Zasady odsprzęgania (decoupling)

1. **Każdy system zewnętrzny ma swój adapter integracyjny = Anti-Corruption Layer (ACL)**, osobny serwis i repo `int-<system>` (np. `int-szkody-vendor`). Tylko adapter zna model, protokół, błędy i dziwactwa systemu zewnętrznego.
2. **Model zewnętrzny nie przecieka.** Reszta naszego systemu widzi wyłącznie nasze **zdarzenia integracyjne** i **nasz port** (interfejs w języku naszej domeny). Pilnuje tego mechanicznie:
   - test architektury / lint: klient SDK dostawcy importowany tylko w `int-*`,
   - katalog: tylko adaptery mają zależność `dependsOn: external:<system>`.
3. **Jasna własność danych.** System zewnętrzny jest źródłem prawdy dla swojej części procesu (np. decyzja o szkodzie). My trzymamy **lokalną projekcję** (status widoczny dla mieszkańca) i nigdy nie udajemy, że jest źródłem prawdy.
4. **Nasz proces nie może stanąć, bo zewnętrzny leży.** Przyjmujemy zgłoszenie lokalnie, kolejkujemy, pokazujemy stan pośredni („przyjęte, oczekuje na rejestrację”).
5. **Wymienialność.** Adapter za portem + feature flag: `fake` / `vendor-v1` / `nowy-system`. Migracja na inny system szkód = nowy adapter, reszta bez zmian (strangler fig po naszej stronie).
6. **Korelacja i idempotencja.** Każde wywołanie ma nasz `correlationId` + klucz idempotencji. Mapowanie `naszeId ↔ zewnętrzneId` trzyma adapter.
7. **Uzgadnianie (reconciliation).** Job w adapterze porównuje okresowo stany po obu stronach i generuje zdarzenia korygujące lub alerty. Integracje z systemami, które nie gwarantują dostarczenia, zawsze potrzebują reconciliation.

## 2. Kiedy i jak integrować (macierz decyzji)

| Sposób | Kiedy | Uwagi |
|---|---|---|
| **Link-out / osadzenie UI** (deep link z SSO, iframe, web component dostawcy) | cały proces należy do zewnętrznego, nie potrzebujemy jego danych | najtańsze; brak integracji danych. Często dobre **pierwsze wydanie** |
| **Synchroniczne REST/SOAP** przez adapter | potrzebna natychmiastowa odpowiedź (walidacja numeru lokalu, słowniki) i system jest wystarczająco niezawodny | timeout, circuit breaker, retry z backoffem, **fallback** (cache, stan „niezweryfikowane”). Nigdy łańcuch synchronicznych wywołań przez kilka systemów |
| **Asynchronicznie przez kolejkę** (adapter = konsument/producent) | proces długi, system zawodny lub wolny, potrzebny bufor | domyślny wybór dla zapisów do systemów zewnętrznych |
| **Webhooki od dostawcy** | dostawca umie powiadamiać | adapter weryfikuje podpis, zapisuje do inbox, publikuje nasze zdarzenie; plus polling jako zabezpieczenie |
| **Polling** | brak webhooków | adapter z harmonogramem, znacznik „od kiedy”, idempotencja |
| **Pliki / batch** (SFTP, CSV, XML) | legacy umie tylko to | adapter zamienia plik na zdarzenia i odwrotnie; walidacja schematu pliku; archiwum plików |
| **CDC z bazy legacy** (Debezium) | legacy nie emituje zdarzeń, a mamy dostęp do bazy | silne sprzężenie ze schematem: tylko w adapterze, tłumaczenie na zdarzenia domenowe od razu; dobre przy stranglerze naszego własnego legacy |
| **Workflow engine** (Temporal, Camunda) | proces wieloetapowy z czekaniem (dni/tygodnie), kompensacjami, ludzkimi krokami | patrz pkt 5 |

## 3. Przykład: zgłoszenie szkody w spółdzielni

```
[shell] → mfe-szkody → API GW → svc-zgloszenia (nasza domena)
                                     │  zapis + outbox
                                     ▼
                          event: zgloszenia.SzkodaZgloszona.v1
                                     │
                                     ▼
                          int-szkody-vendor (ACL) ──REST/SOAP/plik──► system szkód (zewn.)
                                     │  ◄── webhook / polling / plik zwrotny
                                     ▼
              event: szkody.SzkodaZarejestrowana.v1 / szkody.StatusSzkodyZmieniony.v1
                                     │
                 ┌───────────────────┴───────────────────┐
                 ▼                                       ▼
     svc-zgloszenia (projekcja statusu)        svc-powiadomienia (mail/SMS/push)
```

- `svc-zgloszenia` jest właścicielem: formularz, załączniki, dane mieszkańca/lokalu, **status widoczny dla mieszkańca**.
- System zewnętrzny jest właścicielem: rejestracji szkody, likwidacji, decyzji, wypłaty.
- Statusy zewnętrzne (np. 14 statusów dostawcy) adapter mapuje na **nasze** (np. 5: `Przyjęte`, `Zarejestrowane`, `W trakcie`, `Zakończone`, `Odrzucone`). Mapowanie to kod z testami (golden files z prawdziwych odpowiedzi).
- Gdy system szkód nie działa: zgłoszenie przyjęte, event czeka w kolejce / retry, mieszkaniec widzi „Przyjęte”. Po N godzinach alert operacyjny.
- Załączniki: trzymamy u siebie (object storage), adapter przekazuje je dostawcy w jego formacie. Nie każemy innym serwisom znać limitów dostawcy.
- Faza 0 (szybki start): link-out do portalu dostawcy z SSO. Faza 1: zgłoszenie przez adapter. Faza 2: statusy zwrotne. Kolejne fazy nie zmieniają frontu ani `svc-zgloszenia`, tylko adapter.

## 4. Kolejki i zdarzenia: standardy

### Rodzaje komunikatów
| Rodzaj | Zasięg | Stabilność | Przykład |
|---|---|---|---|
| **Zdarzenie domenowe** | wewnątrz serwisu | może się zmieniać | `SzkodaUtworzona` w agregacie |
| **Zdarzenie integracyjne** (published language) | między serwisami | **wersjonowane, kontrakt** | `zgloszenia.SzkodaZgloszona.v1` |
| **Komenda** | do jednego odbiorcy | kontrakt | `szkody.ZarejestrujSzkode` (do adaptera) |

Zasada: zdarzenia domenowe **nie** wychodzą wprost na zewnątrz. Serwis publikuje osobno zaprojektowane zdarzenia integracyjne.

### Standardy dla wszystkich serwisów (w templatach)
- **Koperta CloudEvents** (`id`, `source`, `type`, `time`, `subject`, `datacontenttype`, + `correlationid`, `causationid` jako rozszerzenia).
- **AsyncAPI 3** jako kontrakt każdego producenta/konsumenta, w repo serwisu, publikowany do rejestru.
- **Schema registry** (Apicurio — OSS, lub Confluent) z kompatybilnością `BACKWARD`; format JSON Schema lub Avro/Protobuf.
- Nazewnictwo: `<domena>.<Zdarzenie>.v<N>`; temat/kolejka per domena.
- **Transactional outbox** po stronie producenta (zapis zmiany i zdarzenia w jednej transakcji). **Inbox / idempotentny konsument** po stronie odbiorcy (dedup po `id`).
- Retry z backoffem → **DLQ** + narzędzie do przeglądu/ponownego wysłania. Klucz partycji = id agregatu (kolejność per agregat).
- Wybór: zdarzenie-notyfikacja (mało danych, konsument dopyta) vs **event-carried state transfer** (pełne dane; konsument trzyma projekcję). Do integracji z zewnętrznymi zwykle ECST.
- Dokumentacja: **EventCatalog** w repo systemowym, generowany z AsyncAPI (kto produkuje, kto konsumuje).

### Broker
| Broker | Kiedy |
|---|---|
| **Kafka** (lub Redpanda) | strumienie zdarzeń, replay, projekcje, CDC, duży wolumen |
| **RabbitMQ** | komendy, kolejki zadań, routing, mniejsza skala |
| **Azure Service Bus / AWS SQS+SNS** | gdy chmura zarządzana jest wymogiem |
| **NATS JetStream** | lekkość, edge, prostota |

Do decyzji. Często Kafka dla zdarzeń integracyjnych + RabbitMQ/Service Bus dla komend do adapterów.

### Biblioteki per stack (stan XII 2026)
- **Java:** Spring Cloud Stream / Spring for Apache Kafka, Spring Modulith (event publication registry = outbox).
- **.NET:** **MassTransit v9 jest komercyjny** (licencja wymagana w runtime; v8 Apache 2.0, poprawki bezpieczeństwa do końca 2026). Alternatywy: **Wolverine** (OSS, outbox/inbox wbudowane), **Rebus** (MIT), Brighter. Rekomendacja: Wolverine.
- **Python:** FastStream (Kafka/RabbitMQ/NATS, generuje AsyncAPI).
- **Rust:** rdkafka, lapin (RabbitMQ), async-nats; outbox własny.
- **Front:** brak bezpośredniego dostępu do brokera. Statusy na żywo przez BFF: SSE / WebSocket.

## 5. Długie procesy biznesowe (saga)

- **Choreografia** (serwisy reagują na zdarzenia): dobra dla 2–3 kroków. Przy większej liczbie kroków proces jest niewidoczny i trudny do debugowania, także dla agenta.
- **Orkiestracja**: proces jawnie w kodzie/modelu, kompensacje, timery („jeśli dostawca nie odpowie w 48 h → eskalacja”).
  - **Temporal** (MIT, code-first, SDK Java/.NET/Python/TS/Go): dla agentów najlepszy, bo proces to zwykły kod z testami (time-skipping w testach).
  - **Camunda 8** (BPMN, kroki ludzkie): od 8.6 **produkcja self-managed wymaga licencji**. Rozważyć tylko przy wymogu BPMN dla biznesu.
- Dla spółdzielni: proces „szkoda” = workflow w adapterze lub osobnym `proc-szkody`: rejestracja → czekanie na status → przypomnienia → zamknięcie, z timerami i eskalacją.

## 6. Testowanie integracji z systemami, których nie kontrolujemy

| Poziom | Co | Gdzie | Blokuje |
|---|---|---|---|
| Mapowanie | testy tłumaczeń na **golden files** (nagrane, zanonimizowane prawdziwe odpowiedzi/pliki) | repo adaptera, PR | tak |
| Adapter vs **symulator** | adapter + stanowy fake systemu zewnętrznego (scenariusze: OK, błąd, timeout, duplikat, opóźniony webhook) | repo adaptera, PR | tak |
| Odporność | **Toxiproxy** (opóźnienia, zerwania), testy retry/DLQ/idempotencji | repo adaptera, PR/nightly | tak |
| Kontrakt nasz ↔ adapter | AsyncAPI + Pact message / Microcks | repo adaptera i konsumentów | tak |
| **Drift dostawcy** | zestaw testów **na sandboxie dostawcy** (walidacja schematu + zachowania) | nightly | nie; alert + issue |
| E2E systemowe | domyślnie z **symulatorem**; na stage z testowym środowiskiem dostawcy | e2e-system | dev: tak, stage: raport |
| Produkcja | syntetyczne zgłoszenie testowe (jeśli dostawca pozwala) + monitoring reconciliation | prod | alert |

**Symulator systemu zewnętrznego** to pełnoprawny artefakt, utrzymywany w repo adaptera i publikowany jako obraz:
- implementuje podzbiór API dostawcy, ze stanem (np. zarejestrowane szkody),
- **admin API do scenariuszy** (wymuś błąd, zmień status, wyślij webhook),
- używany: lokalnie przez agentów (`just dev`), w CI, w E2E na dev.
- Narzędzia: WireMock (scenariusze stanowe), Microcks (z OpenAPI/WSDL/AsyncAPI), albo mały własny serwis, gdy logika jest bogata.

Sandbox dostawcy rzadko odpowiada produkcji. Traktujemy go jako **detektor dryfu**, nie jako środowisko do testów blokujących.

**Agenci:** nigdy nie wołają prawdziwego systemu zewnętrznego (`permissions.deny` na hosty dostawcy, brak sekretów w środowisku agenta). Pracują wyłącznie na symulatorze. Dokumentacja dostawcy (PDF, WSDL, OpenAPI, przykłady) leży w `docs/references/` adaptera, przekonwertowana do markdownu.

## 7. Wiedza o systemach zewnętrznych w repo systemowym

```
system-<nazwa>/external/
  szkody-vendor/
    README.md            # co robi, właściciel po stronie dostawcy, SLA, okna serwisowe, kontakt
    capabilities.md      # które części przypadków użycia są TAM, a które U NAS
    integration.md       # sposób integracji, mapowanie statusów, błędy, limity
    environments.md      # sandbox/test/prod, jak uzyskać dostęp (bez sekretów)
```

Proces w `domain/processes/zgloszenie-szkody.md` oznacza kroki zewnętrzne jako **[EXT: szkody-vendor]**. Agent od razu wie, gdzie kończy się nasz system.

## 8. Katalog templatów (rozszerzony)

| Template | Stack | Zawartość charakterystyczna |
|---|---|---|
| `system-wrapper` | — | submoduły, workspace, wiedza systemowa, kompozycja, E2E (dok. 04) |
| `svc-api` | Java / .NET / Rust / Python | REST + OpenAPI, warstwy, outbox, OTel, Testcontainers |
| `svc-worker` | j.w. | konsument/producent kolejek, inbox, DLQ, AsyncAPI |
| **`int-adapter`** | j.w. (głównie Java/.NET) | port + ACL, klient dostawcy, mapowanie z golden files, **symulator** (osobny moduł/obraz), reconciliation job, drift tests nightly, Toxiproxy |
| **`ext-simulator`** | lekki (Python/Node/WireMock) | stanowy fake + admin API scenariuszy (gdy symulator ma być współdzielony) |
| `proc-workflow` | Temporal (Java/.NET/Python/TS) | workflow + activities, testy time-skipping, kompensacje |
| `bff` | .NET / Node | agregacja dla frontu, SSE/WebSocket, auth |
| `mfe-remote` | Angular (Native Federation) / React (MF 2.0) | standalone + w shellu, eksport typów, Storybook |
| `shell-app` | Angular / React | manifest + override, fallback remote'ów, auth |
| `lib` | per stack | paczka współdzielona, semver checks, publikacja |
| `contracts` | — | (opcjonalnie) wspólne schematy zdarzeń / CloudEvents, lint (Spectral, AsyncAPI CLI) |
| `agent-langgraph` | Python | DeepAgents/LangGraph, evals, prompty jako pliki |
| `batch-job` | per stack | zadania cykliczne/pliki, idempotencja |
| `e2e-system` | Playwright | testy per proces, tagi domen, symulatory w compose |
| `gitops-env` | Helm/Kustomize | środowiska, promocja |

Wspólny rdzeń wszystkich: AGENTS.md, `.claude/`, `just check|dev|test-contract`, CI reusable, `catalog-info.yaml`, OTel, Renovate, bramki z dok. 02.

## Źródła
- ACL: [Microsoft: Anti-corruption layer](https://learn.microsoft.com/azure/architecture/patterns/anti-corruption-layer), [AWS: ACL pattern](https://docs.aws.amazon.com/en_en/prescriptive-guidance/latest/cloud-design-patterns/acl.html), [Fowler: Patterns of Legacy Displacement](https://martinfowler.com/articles/patterns-legacy-displacement/legacy-mimic.html), [ACL dla legacy DB](https://dev.to/gabrielanhaia/the-anti-corruption-layer-for-a-legacy-database-you-cannot-replace-3fp5), [ACL przy migracji dostawcy](https://dev.to/gabrielanhaia/the-anti-corruption-layer-that-saves-your-next-vendor-migration-3m5i)
- Sandboxy i dryf: [Stack Overflow: sandbox never matches production](https://stackoverflow.blog/2026/10/13/why-your-sandbox-never-quite-matches-production-and-why-that-s-fine/), [DevOps.com: sandbox testing when you don't own the dependency](https://devops.com/sandbox-testing-for-api-heavy-systems-what-changes-when-you-dont-own-the-dependency/), [Contract testing z legacy](https://softwaremodernizationservices.pages.dev/insights/contract-testing-microservices-legacy)
- .NET messaging: [MassTransit v9](https://masstransit.io/introduction/v9-announcement), [Milan Jovanović: MassTransit going commercial](https://milanjovanovic.tech/blog/mediatr-and-masstransit-going-commercial-what-this-means-for-you), [Wolverine](https://raw.githubusercontent.com/JasperFx/wolverine/main/README.md), [Rebus](https://www.nuget.org/packages/Rebus)
- Workflow: [Camunda vs Temporal 2026](https://automationatlas.io/guides/camunda-vs-temporal-2026-comparison/), [Camunda 8 self-managed licencja](https://forum.camunda.io/t/camunda-8-self-managed-free-edition-in-production-and-enterprise-feature-differences/68245)
