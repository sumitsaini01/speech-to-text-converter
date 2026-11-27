# Speech-to-Text Converter

A speech-to-text application with browser-based live transcription, uploaded-audio transcription, transcript management, and local-model AI assistance.

## Architecture

- **Frontend:** React.js and Tailwind CSS.
- **Main backend:** Java/Spring Boot modular monolith. It owns authorization and all database access.
- **Database:** PostgreSQL; the reviewed schema and Issues 1–8 decisions are documented under `docs/database/`. The schema was successfully executed and validated against PostgreSQL 16.16; catalog verification and all seven audio-cleanup trigger scenarios passed. Database migrations have not yet been created.
- **Processing service:** Separate Python/FastAPI service for uploaded audio, using FFmpeg and Whisper/faster-whisper.
- **Live transcription:** Browser Web Speech API.
- **AI:** Ollama with open-weight local models.
- **Communication:** REST APIs under `/api/v1`.
- **Async work:** Database-backed processing jobs. Redis, Kafka, and Kubernetes are not in the initial architecture.

The product includes account management and email verification, dashboard, live and uploaded transcription, transcript editing/history, AI summaries/notes/quizzes/Q&A/correction, and Chrome extension integration. AI outputs are separate from original transcripts; correction suggestions require user review. Uploaded audio is deleted by default after successful transcription and retained when transcription fails. Transcripts autosave periodically and may be empty.

## Repository layout

```text
docs/architecture/   Approved architecture and setup documentation
frontend/             React and Tailwind client (not implemented yet)
backend/              Spring Boot modular monolith (not implemented yet)
processing-service/   FastAPI processing service (not implemented yet)
chrome-extension/     Chrome extension integration (not implemented yet)
infrastructure/       Reserved for future setup/deployment configuration
```

## Development status

This repository currently contains architecture and database documentation with empty service directories. It does not include application source code, dependency manifests, database migrations, or API endpoint definitions. Application implementation and application-level behavior testing are still pending. API contracts and detailed component designs remain pending from the System Design discussions.

See [Architecture Overview](docs/architecture/overview.md), [Development Setup](docs/architecture/development-setup.md), [Dependency Map](docs/architecture/dependency-map.md), and [Open Design Inputs](docs/architecture/open-design-inputs.md) before beginning component implementation.
