# Development Setup Plan

## Current environment inventory

The local environment used for database validation has PostgreSQL 16.16 installed, with the PostgreSQL service running on port 5432. The dedicated `speech_to_text_schema_validation` database was used to execute and validate the schema successfully. This records the inspected development environment only; PostgreSQL is not assumed to be installed or configured on every developer's machine. The initial workspace inspection found Node.js `v24.15.0` and npm `11.12.1`. Python, the .NET SDK, and Cargo were not available; Go was available but is not part of this approved stack. Java, FFmpeg, and Ollama availability has not been checked. No application dependencies are installed by this setup plan.

## Required runtimes and tools

| Component | Requirement | Status / notes |
| --- | --- | --- |
| Frontend | Node.js and npm | Present: Node.js 24.15.0, npm 11.12.1. Exact frontend dependency versions are pending. |
| Main backend | Java JDK and a build tool | JDK/build tool and versions are not yet checked or selected. Use versions compatible with the approved Spring Boot version once selected. |
| Database | PostgreSQL server and client tools as needed | Verified locally: PostgreSQL 16.16 service running on port 5432; schema execution and database-level validation succeeded in `speech_to_text_schema_validation`. Fresh-machine installation/provisioning instructions remain necessary. |
| Processing service | 64-bit CPython 3.13.x, `pip`, and `venv` | Python is currently unavailable. 3.13.x is the proposed conservative target; confirm native package compatibility before installation/pinning. |
| Audio | FFmpeg | Availability/version not checked. Required for the approved audio-processing path. |
| Local AI | Ollama and selected open-weight model(s) | Availability, model choice, and hardware requirements are pending. |
| Browser | Chrome-compatible browser with microphone permission | Required for the Chrome extension and browser-based live transcription. Supported browser/version policy remains pending. |
| Version control | Git | Repository was not initialized at the time of this documentation task; initialization is performed for this skeleton. |

Python's official Windows documentation recommends obtaining CPython through its Python install manager or official Python downloads. This project should use the 64-bit x86 installer/manager where the development machine is x64; use the ARM64 build only on an ARM64 Windows machine. The recommended 3.13.x target is a project compatibility choice, not a statement that it is the newest Python release. Validate it with the chosen faster-whisper/CTranslate2 versions before installing dependencies.

References: [Python Windows downloads](https://www.python.org/downloads/windows/) and [Using Python on Windows](https://docs.python.org/3.14/using/windows.html).

## Dependency groups (not installed or version-pinned)

- Frontend: React.js, Tailwind CSS, and build/test tooling selected with the frontend design.
- Main backend: Spring Boot modules, PostgreSQL driver, validation/security libraries, and test tooling selected against the approved API and authentication designs.
- Processing service: FastAPI, ASGI server, faster-whisper, audio handling libraries, and test tooling selected against target platforms and model/runtime requirements.
- Local AI/audio: Ollama model artifacts and FFmpeg installation. They are local/runtime requirements, not assumed application package dependencies.
- Extension: Chrome extension platform APIs and build tooling selected after its manifest, permissions, and integration contract are supplied.

No package manifests or lock files are added at this stage.

## Planned local setup flow

After runtime versions and designs are approved:

1. Install/select supported Java JDK, Python 3.13.x, PostgreSQL, FFmpeg, and Ollama versions. This repository task does not install them.
2. Create a Python virtual environment inside the processing service and install only its reviewed, pinned dependency set.
3. Install frontend and backend dependencies using their selected manifests and build tools.
4. Configure local environment variables from documented examples; keep secrets and `.env` files out of version control.
5. Configure the local database against `docs/database/schema.sql` and configure model/service addresses after API contracts and model choices are supplied.
6. Add documented per-service run and test commands as each component is implemented.

## Security and operations notes

- Spring Boot owns authorization and all database access.
- Do not expose database credentials to the frontend or processing service.
- Do not commit secrets, local environment files, audio uploads, model caches, or generated build artifacts.
- Audio success/failure retention behavior must follow the approved rules. Other storage and retention details remain pending.
- Initial development does not add Redis, Kafka, or Kubernetes.
