# Component Dependency Map

This sequence reflects the approved architecture and the known component dependencies. Detailed implementation order within a component remains subject to the supplied API contracts, schema, and component designs.

## Runtime relationship

```text
React + Tailwind frontend ── REST (/api/v1) ──> Spring Boot modular monolith ──> PostgreSQL
                                                       │
                                                       └── REST processing contract ──> FastAPI service
                                                                                          ├── FFmpeg
                                                                                          └── Whisper/faster-whisper

Frontend microphone capture ──> Browser Web Speech API
Spring Boot AI workflows ──> Ollama (exact integration boundary pending)
Chrome extension ──> approved integration contract (pending)
```

The arrows show architectural relationships, not finalized endpoint or payload definitions. Spring Boot exclusively owns authorization and database access. Job state is database-backed; no Redis or Kafka queue is introduced initially.

## Proposed implementation sequence

1. **Design inputs and contracts:** use the reviewed PostgreSQL schema in `docs/database/`; receive and review the API contracts and detailed component designs. Resolve the open inputs that block a component without inventing replacements.
2. **Repository/runtime foundations:** establish per-service manifests, configuration conventions, local run instructions, and test tooling after compatible versions are selected.
3. **Backend persistence and module foundation:** implement Spring Boot modular structure and PostgreSQL access from the supplied schema. Keep database access within Spring Boot.
4. **Authentication and account management:** implement the approved account and email-verification flows, enforcing the supplied authorization behavior.
5. **Transcript and processing-job foundation:** implement transcript management/autosave and database-backed asynchronous job state against the finalized schema and contracts. Preserve support for empty transcripts.
6. **Processing service:** implement the FastAPI processing contract, uploaded-audio handling, FFmpeg operations, and faster-whisper transcription. Apply audio deletion after successful transcription and retention on failure.
7. **Frontend core:** implement dashboard, account screens, upload flow, transcript editing/history, and periodic autosave using the approved API contracts. Add live microphone transcription using browser Web Speech API.
8. **AI capabilities:** implement summaries, notes, customizable quizzes, hybrid Q&A, and correction suggestions through Ollama. Keep generated artifacts separate from original transcripts and require review before applying corrections.
9. **Chrome extension integration:** implement only after its permissions and communication contract are defined.
10. **Integration and verification:** exercise approved APIs, authorization boundaries, async success/failure paths, audio retention behavior, and component-level tests.

## Dependency constraints

- Frontend integration depends on finalized REST contracts and authentication behavior.
- Backend persistence depends on the supplied PostgreSQL schema; no fields or migrations should be inferred.
- Processing service integration depends on the backend-to-service contract and upload/storage design.
- AI features depend on model selection, prompt/input boundaries, and persistence decisions for generated outputs.
- Extension work depends on extension permissions, authentication integration, and browser-facing API decisions.
