# Project Structure

The repository uses the approved top-level layout. The service directories are intentionally empty of application source until their detailed designs and implementation tasks are approved.

```text
speech-to-text-converter/
├── docs/
│   ├── architecture/
│   │   ├── overview.md
│   │   ├── project-structure.md
│   │   ├── development-setup.md
│   │   ├── dependency-map.md
│   │   └── open-design-inputs.md
│   └── database/
│       ├── schema.sql
│       ├── schema-overview.md
│       ├── relationships.md
│       └── review-notes.md
├── frontend/
│   └── .gitkeep
├── backend/
│   └── .gitkeep
├── processing-service/
│   └── .gitkeep
├── chrome-extension/
│   └── .gitkeep
├── infrastructure/
│   └── .gitkeep
├── .gitignore
└── README.md
```

## Directory responsibilities

| Directory | Responsibility |
| --- | --- |
| `docs/architecture/` | Approved architecture, setup plan, dependency sequence, and unresolved design inputs. |
| `frontend/` | React.js and Tailwind CSS web client. No source is present yet. |
| `backend/` | Java/Spring Boot modular monolith; owns authorization and database access. No source is present yet. |
| `processing-service/` | Python/FastAPI processing service for uploaded audio and transcription. No source is present yet. |
| `chrome-extension/` | Chrome extension integration. Scope and implementation remain pending its detailed design. |
| `infrastructure/` | Future local/deployment configuration. No infrastructure tooling is selected or added yet. |

The database schema and its supporting documentation are present under `docs/database/`; the schema has been validated against PostgreSQL 16.16. Backend implementation, migrations, API definitions, and application source code have not yet started. Internal module/package layouts and test directories will be established from the detailed component designs.
