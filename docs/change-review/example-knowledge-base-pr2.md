## Review pack

Base `81cc9cb`, head `a8b62e2`: 17 files, +695 -53 lines
(1 generated files not shown: lockfiles, snapshots).

Before reading the code: is every part of this change needed, could it be simpler, could it be split?

### Review first (risk, whatever the size)

- `.claude/skills/add-source/SKILL.md` (modified, +2 -1)
- `compose.yaml` (modified, +38 -1)
- `justfile` (modified, +5 -1)
- `pyproject.toml` (modified, +10 -3)
- `sources.yaml` (modified, +16 -1)
- `tests/architecture/test_architecture.py` (modified, +8 -0)

### Change map

Layers top-down. Green added, blue modified, red deleted, thick border review first.
An arrow A --> B means A mentions B's name (textual reference: verify it in the code).

```mermaid
flowchart TD
  subgraph L_Delivery__API__MCP__CLI["Delivery: API, MCP, CLI"]
    n10["bootstrap.py<br/>+11 -3"]
  end
  subgraph L_Application__use_cases__ports["Application: use cases, ports"]
    n9["sources.py<br/>+26 -1"]
  end
  subgraph L_Infrastructure__PostgreSQL__AGE__models__connectors["Infrastructure: PostgreSQL, AGE, models, connectors"]
    n11["connectors.py<br/>+119 -13"]
    n12["embedders.py<br/>+55 -11"]
    n13["parsers.py<br/>+121 -10"]
    n14["settings.py<br/>+10 -1"]
  end
  subgraph L_Knowledge__ontology__sources__eval["Knowledge: ontology, sources, eval"]
    n8["sources.yaml<br/>+16 -1"]
  end
  subgraph L_Build__deploy__config["Build, deploy, config"]
    n4["compose.yaml<br/>+38 -1"]
    n7["pyproject.toml<br/>+10 -3"]
  end
  subgraph L_Other["Other"]
    n1["SKILL.md<br/>+2 -1"]
    n2[".copier-answers.yml<br/>+1 -1"]
    n3["README.md<br/>+8 -5"]
    n5["ingestion.md<br/>+35 -1"]
    n6["justfile<br/>+5 -1"]
  end
  subgraph L_Tests["Tests"]
    n15["test_architecture.py<br/>+8 -0"]
    n16["test_ingestion_adapters.py<br/>+207 -0"]
    n17["test_sources.py<br/>+23 -0"]
  end
  n1 --> n5
  n1 --> n8
  n1 --> n9
  n1 --> n10
  n1 --> n11
  n1 --> n14
  n3 --> n8
  n3 --> n9
  n3 --> n11
  n4 --> n8
  n4 --> n9
  n5 --> n4
  n5 --> n8
  n5 --> n9
  n5 --> n10
  n5 --> n11
  n5 --> n13
  n6 --> n4
  n6 --> n7
  n6 --> n8
  n6 --> n9
  n7 --> n14
  n8 --> n9
  n9 --> n5
  n9 --> n8
  n10 --> n5
  n10 --> n8
  n10 --> n9
  n10 --> n11
  n10 --> n12
  n10 --> n13
  n10 --> n14
  n11 --> n10
  n14 --> n4
  n14 --> n8
  n14 --> n9
  n15 --> n10
  n15 --> n11
  n15 --> n12
  n15 --> n13
  n15 --> n14
  n16 --> n11
  n16 --> n12
  n16 --> n13
  n17 --> n8
  n17 --> n9
  classDef added fill:#c8e6c9,stroke:#2e7d32,color:#000
  classDef modified fill:#bbdefb,stroke:#1565c0,color:#000
  classDef deleted fill:#ffcdd2,stroke:#c62828,color:#000,stroke-dasharray:4
  classDef risk stroke:#e65100,stroke-width:4px
  class n1 modified
  class n1 risk
  class n2 modified
  class n3 modified
  class n4 modified
  class n4 risk
  class n5 modified
  class n6 modified
  class n6 risk
  class n7 modified
  class n7 risk
  class n8 modified
  class n8 risk
  class n9 modified
  class n10 modified
  class n11 modified
  class n12 modified
  class n13 modified
  class n14 modified
  class n15 modified
  class n15 risk
  class n16 added
  class n17 modified
```

### Files

| Layer | File | Status | Lines | Review first |
|---|---|---|---|---|
| Delivery: API, MCP, CLI | `src/kb/bootstrap.py` | modified | +11 -3 |  |
| Application: use cases, ports | `src/kb/application/sources.py` | modified | +26 -1 |  |
| Infrastructure: PostgreSQL, AGE, models, connectors | `src/kb/infrastructure/connectors.py` | modified | +119 -13 |  |
| Infrastructure: PostgreSQL, AGE, models, connectors | `src/kb/infrastructure/embedders.py` | modified | +55 -11 |  |
| Infrastructure: PostgreSQL, AGE, models, connectors | `src/kb/infrastructure/parsers.py` | modified | +121 -10 |  |
| Infrastructure: PostgreSQL, AGE, models, connectors | `src/kb/infrastructure/settings.py` | modified | +10 -1 |  |
| Knowledge: ontology, sources, eval | `sources.yaml` | modified | +16 -1 | yes |
| Build, deploy, config | `compose.yaml` | modified | +38 -1 | yes |
| Build, deploy, config | `pyproject.toml` | modified | +10 -3 | yes |
| Other | `.claude/skills/add-source/SKILL.md` | modified | +2 -1 | yes |
| Other | `.copier-answers.yml` | modified | +1 -1 |  |
| Other | `README.md` | modified | +8 -5 |  |
| Other | `docs/references/ingestion.md` | modified | +35 -1 |  |
| Other | `justfile` | modified | +5 -1 | yes |
| Tests | `tests/architecture/test_architecture.py` | modified | +8 -0 | yes |
| Tests | `tests/integration/test_ingestion_adapters.py` | added | +207 -0 |  |
| Tests | `tests/unit/application/test_sources.py` | modified | +23 -0 |  |

### Tests

- modified: `tests/architecture/test_architecture.py`
- added: `tests/integration/test_ingestion_adapters.py`
- modified: `tests/unit/application/test_sources.py`
