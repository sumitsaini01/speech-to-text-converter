# PostgreSQL Schema Overview

## Status and scope

This document describes the schema after the finalized review decisions for Issues 1–8 were applied. It was executed successfully against PostgreSQL 16.16. Structural catalog verification passed: 16 tables, 10 enum types, 20 foreign keys, 16 unique constraints, 26 check constraints, and 63 total indexes were found. All seven audio-cleanup trigger scenarios passed. Application/service behavior has not been validated; the schema has not yet been converted into migrations. Application/service requirements below are design requirements, not claims that the database alone enforces them.

The schema contains 10 enum types and 16 tables. The proposed transcript search vector is excluded from `schema.sql` and recorded separately in `review-notes.md`.

## Enum types

| Type | Values |
| --- | --- |
| `account_status` | `PENDING_VERIFICATION`, `ACTIVE`, `DISABLED`, `DELETION_PENDING`, `DELETED` |
| `transcript_source_type` | `LIVE`, `UPLOAD`, `MANUAL` |
| `transcript_change_type` | `INITIAL_TRANSCRIPTION`, `MANUAL_EDIT`, `RESTORE`, `AI_CORRECTION`, `IMPORT` |
| `audio_retention_preference` | `KEEP`, `DELETE_AFTER_TRANSCRIPTION` |
| `audio_file_status` | `UPLOADED`, `AVAILABLE`, `DELETE_PENDING`, `DELETED`, `DELETE_FAILED` |
| `audio_cleanup_task_status` | `PENDING`, `PROCESSING`, `COMPLETED`, `FAILED` |
| `processing_job_type` | `TRANSCRIPTION`, `AI_SUMMARY`, `AI_NOTES`, `AI_QUIZ`, `AI_QA`, `AI_CORRECTION` |
| `processing_job_status` | `PENDING`, `DISPATCHING`, `PROCESSING`, `COMPLETED`, `FAILED`, `CANCEL_REQUESTED`, `CANCELLED` |
| `processing_failure_category` | `VALIDATION`, `TRANSIENT`, `PERMANENT`, `RESOURCE_LIMIT`, `DEPENDENCY_UNAVAILABLE`, `UNKNOWN` |
| `ai_output_type` | `SUMMARY`, `NOTES`, `QUIZ`, `QA`, `CORRECTION` |

## Tables

### `users`

Account identity and status: UUID primary key, name, email, password hash, verification timestamp, account status, token version, and creation/update timestamps. Checks require a nonblank trimmed name and nonnegative token version. A unique expression index enforces uniqueness over `LOWER(email)`; additional indexes cover status and descending creation time.

### `roles`

Role catalog with UUID primary key, unique required name, and optional description. The supplied SQL seeds `STUDENT` and `ADMIN` rows.

### `user_roles`

User-to-role join table with composite primary key `(user_id, role_id)`. Its foreign keys cascade user deletion and restrict role deletion. An index supports lookups by role.

### `user_preferences`

One preference row per user, keyed by `user_id`. Stores optional preferred language and AI language, a theme defaulting to `SYSTEM`, and timestamps. The theme check allows `LIGHT`, `DARK`, or `SYSTEM`.

### `email_verification_tokens`

Hashed verification tokens associated with a user, with expiry, optional use time, and creation time. The token hash is unique. Indexes cover user and expiry. Application requirements: generate cryptographically secure random tokens, store only hashes, serialize issuance per user and invalidate prior unused tokens when issuing a new token, validate both unused status and expiry, and consume a token atomically to prevent concurrent reuse. Exact expiry duration is application configuration.

### `refresh_tokens`

Hashed refresh token, token family, optional replacement token, expiry/revocation/use timestamps, optional revocation reason, and creation time. User deletion cascades. Replacement references another refresh-token row and is set null when that row is deleted. The revocation reason is restricted by a check constraint. Indexes cover user, family, expiry, and active tokens by user/expiry. Application requirements: allow multiple active sessions per user, use a distinct family per login session, rotate after successful use, store only hashes, and atomically detect reuse of a rotated/revoked token and revoke its affected family. No one-active-token-per-user constraint is present. Exact expiry duration is application configuration.

### `password_reset_tokens`

Hashed password-reset token associated with a user, with expiry, optional use time, and creation time. The token hash is unique. Indexes cover user and expiry. Application requirements: generate cryptographically secure random tokens, store only hashes, serialize issuance per user and invalidate prior unused tokens when issuing a new token, validate expiry and unused status, and consume transactionally to prevent concurrent reuse. Exact expiry duration is application configuration.

### `transcripts`

Transcript ownership, title, optional original text, current text (default empty string), current version (default zero), source type, optional language, lock version, timestamps, and optional soft-delete time. The title must be nonblank after trimming; versions must be nonnegative. `(id, user_id)` is also unique to support owner-scoped composite references. The index `idx_transcripts_user_updated_at` covers `(user_id, updated_at DESC)` and supports retrieving a user's transcripts in most-recently-updated order. Application transaction requirements for synchronizing current text, version, lock version, and version history are documented in `review-notes.md`; the schema has no version-synchronization trigger.

### `transcript_versions`

Versioned transcript content with version number, change type, optional creator, and timestamp. `(transcript_id, version_number)` is unique; version numbers start at 1 or greater. Index supports descending version history per transcript.

### `audio_files`

Uploaded audio metadata and storage key, associated with one transcript and user. Transcript ID and storage key are each unique. Includes optional filename/checksum, required size and MIME type, retention preference (default `DELETE_AFTER_TRANSCRIPTION`), status (default `UPLOADED`), cleanup attempts/error, deleted time, and timestamps. Size must be positive and cleanup attempts nonnegative. A composite owner reference ties the audio row to a transcript owned by the same user. A `BEFORE DELETE` trigger queues a durable cleanup task for audio not already marked `DELETED`, including when a user or transcript deletion cascades to the audio row.

**Storage-key invariant:** Every uploaded audio object must receive a globally unique storage key, and that key must never be reused—even after its `audio_files` row is deleted or its cleanup task is completed. The upload/storage service is responsible for generating a new key for each uploaded object. This lifetime uniqueness is required because the cleanup task's unique `storage_key` constraint treats a repeated key as an already-scheduled object; reusing a key for a different object could suppress its cleanup task. The schema's row-level unique constraints do not independently enforce the full lifetime rule after related rows are removed.

### `audio_cleanup_tasks`

Durable external-object cleanup outbox. Stores UUID task ID, historical `audio_file_id`, independent `storage_key`, task status, attempt count/limit, retry time, processing lease expiry, last error, and lifecycle timestamps. A unique constraint on `storage_key` prevents duplicate tasks for the same storage object. Checks constrain attempts to nonnegative values and within the positive configured maximum; completed status must correspond to a non-null `completed_at`. Partial indexes support due pending task scheduling and processing lease recovery. This table intentionally has no foreign keys to `audio_files`, `transcripts`, or `users`, so tasks survive cascaded deletion of those records. The upload/storage service must enforce the globally unique, never-reused storage-key invariant described under `audio_files`; it ensures this unique constraint cannot mistake a different object for an already-scheduled one.

Application/service cleanup lifecycle: create the durable task and mark the audio row `DELETE_PENDING`; claim pending tasks safely and maintain leases; delete the external object idempotently (missing objects count as success); mark the task complete and, if the audio row remains, mark it `DELETED` with `deleted_at`; on failure store error/attempt details and schedule backoff; after exhausting attempts mark task `FAILED` and any surviving audio row `DELETE_FAILED`; allow controlled manual retry of failed tasks. The schema default `max_attempts = 3` is configurable and is not a finalized runtime retry policy. These worker behaviors are not implemented here.

### `processing_jobs`

Database-backed asynchronous jobs associated with a user and transcript, and optionally with audio and a parent job. Stores job type/status, progress, retry limits/count, unique idempotency key and optional unique external task ID, JSON request object, error details/failure category, retry/lease/cancellation timestamps, lifecycle timestamps, and created/updated times. Checks constrain progress to 0–100, retry values to nonnegative, request JSON to an object, and parent job not to self. Indexes cover user history, transcript history, pending/active work, parent, and type/status. The application/service must enforce the state transitions, retry eligibility, cancellation/completion race behavior, lease recovery, and timestamp semantics recorded in `review-notes.md`; enum membership and row checks alone do not enforce the transition graph.

### `ai_outputs`

Generated AI output linked to a transcript and a unique processing job. Stores output type/language, source transcript version and hash, optional model and prompt version, JSON content, and creation time. Source version must be at least 1 and content must be a JSON object. The job/transcript composite reference ensures the referenced job belongs to the same transcript.

### `quiz_questions`

Question text and optional explanation associated with an AI output, ordered by `question_order`. Order is unique within an output and must be at least 1. Question text must be nonblank after trimming. Includes creation time. The unique constraint on `(ai_output_id, question_order)` supplies its index; the redundant explicit index was removed.

### `quiz_options`

Option text, correctness flag (default false), and order associated with a quiz question. Order is unique within a question and must be at least 1. Option text must be nonblank after trimming. The unique constraint on `(question_id, option_order)` supplies its index; the redundant explicit index was removed. Version 1 supports single-answer multiple-choice questions only. Application validation before save/publish must require 2–6 options, exactly one correct option, and nonempty question and option text. Exactly-one-correct and option-count rules span multiple rows and are not enforced by the current schema.

### `admin_audit_logs`

Audit action type, actor UUID, optional target user/job UUIDs, JSON details (default empty object), optional IP address, and timestamp. Details must be a JSON object. Indexes cover actor/time, target user/time, target job, and action/time. The actor/target UUIDs intentionally have no foreign keys: they are historical references and may no longer resolve to live records after deletion. Application permissions must restrict audit log access and modification/deletion.

## Database-enforced and application-level rules

PostgreSQL enforces declared keys, checks, foreign keys, enum membership, the unique transcript sorting index, the cleanup task uniqueness/attempt checks, and the audio deletion trigger's transactional task insertion. The following remain application/service responsibilities: transcript version synchronization and optimistic concurrency; token issuance, validation, rotation, and family revocation; processing-job transition/retry/lease semantics; cleanup worker claiming, external deletion, backoff, and manual retry; quiz cross-row correctness/count rules; and authorization for audit-log access or mutation. No application service or worker behavior is implemented by these schema documents.

## Schema indexes and constraints

All table-level primary keys, unique constraints, checks, foreign keys, triggers, and named indexes are recorded in `schema.sql`. The SQL is the source of truth for exact definitions; this prose summary is not a replacement for it.
