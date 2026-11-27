# Architecture Overview

## Status

This document records the approved system architecture. The reviewed PostgreSQL schema is documented under `docs/database/`; API contracts and detailed component designs will be supplied separately. This document does not define those missing details.

## Approved technology stack

- **Frontend:** React.js and Tailwind CSS.
- **Main backend:** Java and Spring Boot, implemented as a modular monolith.
- **Database:** PostgreSQL.
- **Processing service:** Separate Python service using FastAPI.
- **Live microphone transcription:** Browser Web Speech API.
- **Uploaded audio transcription:** Whisper/faster-whisper.
- **AI:** Ollama with open-weight local models.
- **Audio processing:** FFmpeg.
- **Service communication:** REST APIs under `/api/v1`.

## Service responsibilities and boundaries

### React frontend (`frontend/`)

Owns the user-facing web interface and coordinates with the backend through the approved REST contract once that contract is supplied. It includes the dashboard, account screens, transcript editing and history, AI feature interfaces, and live microphone experience. Live transcription uses the browser Web Speech API. The frontend does not access PostgreSQL directly.

### Spring Boot backend (`backend/`)

The main application backend and modular monolith. It owns authorization and all database access, including PostgreSQL-backed application state and asynchronous processing jobs. It coordinates application workflows and the separately deployed processing service. Internal module boundaries and exact responsibilities remain subject to the detailed component design.

### FastAPI processing service (`processing-service/`)

A separate Python service responsible for uploaded-audio processing, including FFmpeg-based audio handling and Whisper/faster-whisper transcription. It communicates with the main backend through REST contracts to be supplied. Spring Boot remains the sole owner of database access and authorization.

### PostgreSQL (`infrastructure/` local setup, if later needed)

Stores application data and backs asynchronous processing jobs. The reviewed schema and constraints are documented under `docs/database/`; migration strategy and data retention details beyond the approved audio behavior remain pending. No migrations are included in this repository skeleton.

### Ollama

Provides local open-weight models for AI features. Generated summaries, notes, quizzes, answers, and correction suggestions must remain separate from original transcripts. Text corrections require user review before application. Model selection, prompt/component boundaries, and runtime requirements remain pending.

### Chrome extension (`chrome-extension/`)

Provides the approved Chrome extension integration. Its scope, permissions, communication flow, and relationship to the web application are pending the extension design and API contracts.

### Infrastructure (`infrastructure/`)

Reserved for later local development and deployment configuration. No containers, orchestration, or service configuration are added at this stage. Kubernetes, Redis, and Kafka are not part of the initial architecture.

## Approved product and data behavior

The product includes user authentication and account management, a dashboard, live transcription, uploaded-audio transcription, transcript editing and management, transcript history, AI summaries, notes, quizzes, question answering, text correction, and Chrome extension integration.

The following behavior is fixed:

- Email verification is required.
- Uploaded audio defaults to deletion after successful transcription.
- Uploaded audio is retained when transcription fails.
- Transcript autosave is periodic.
- Empty transcripts are allowed.
- AI question answering uses a hybrid strategy; its detailed strategy is pending.
- Quiz size is customizable.
- Suggested text corrections require user review before application.
- AI-generated outputs remain distinct from original transcripts.
- Processing is asynchronous and backed by database state.

No authentication mechanics, database fields, endpoints, or unprovided business rules are defined here.

## Data and security boundaries

Spring Boot is the only service authorized to access PostgreSQL and enforce application authorization. The processing service handles processing tasks but does not own persistence or user authorization. The frontend communicates through approved APIs and must not contain database credentials. Secrets and local environment files must not be committed.

Exact authentication/session behavior, upload limits, storage location, retention timing, and service-to-service authentication require the pending design inputs.

### Uploaded audio storage keys

Every uploaded audio object must receive a globally unique storage key that is never reused, even after its audio row is deleted or its cleanup task completes. The upload/storage service is responsible for generating a fresh key for every upload. This invariant allows the cleanup task's unique storage-key constraint to deduplicate repeated cleanup scheduling for the same object without suppressing cleanup for a different object. The precise service boundary that owns upload/storage key generation follows the detailed component design; no new service boundary is introduced here.

## Initial deployment constraints

The initial system uses separate frontend, Spring Boot backend, and FastAPI processing service processes, with PostgreSQL and local Ollama as required supporting services. Do not introduce Redis, Kafka, or Kubernetes initially. Local service orchestration and production deployment topology have not yet been selected.
