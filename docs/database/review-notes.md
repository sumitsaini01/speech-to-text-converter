# Database Review Decisions and Implementation Notes

## Review status

Issues 1–8 have finalized design decisions, and the completed static design review is recorded below. The schema was executed successfully against PostgreSQL 16.16; structural catalog verification and all seven audio-cleanup trigger scenarios passed. These results validate database object creation and the tested trigger behavior only. Application/service requirements are documented but have not been implemented or runtime-tested. The schema has not yet been converted into a migration.

## Issue 1 — Transcript ownership and sorting index

- **Decision:** Option B finalized; schema change completed.
- **Resolution:** `idx_transcripts_user_updated_at` exists exactly once on `(user_id, updated_at DESC)`.
- **Reason:** Supports user-scoped transcript retrieval ordered by most recent update.
- The existing `uq_transcripts_id_user` constraint remains unchanged.

The PostgreSQL 16.16 validation confirmed that this index exists once with the expected columns and order, and that `uq_transcripts_id_user` remains present.

## Issue 2 — Duplicate quiz indexes

- **Decision:** Remove the explicit `idx_quiz_questions_output` and `idx_quiz_options_question` indexes; schema change completed.
- **Resolution:** Both explicit indexes have been removed. The unique constraints `uq_quiz_question_order` on `(ai_output_id, question_order)` and `uq_quiz_option_order` on `(question_id, option_order)` remain unchanged and provide indexes for those key combinations.
- No other quiz indexes or constraints were removed.

The PostgreSQL 16.16 catalog review confirmed both unique constraints remain and their supporting indexes exist; the two redundant explicit indexes are absent.

## Issue 3 — Transcript version synchronization

The schema permits `current_version = 0` and permits an empty current transcript. Application/service logic must keep `transcripts.current_text`, `current_version`, `lock_version`, and the matching `transcript_versions` record consistent.

### Finalized version behavior

- A newly created transcript starts with `current_version = 0`; creating it alone does not create a history row.
- The first successful save creates version 1, including when saved content is the empty string.
- Later saves create a version only when content differs from the current content. No-change periodic autosaves create no duplicate version.
- When a version is created, update current text, increment current version and lock version, and insert the matching version-history row in one transaction.

### Required transaction and concurrency behavior

1. Begin a database transaction.
2. For a new content version, update by transcript ID, owner ID, and expected `lock_version` using optimistic locking.
3. Set `current_text` and increment `current_version` and `lock_version`; use the returned version number for history.
4. Insert the corresponding `transcript_versions` row with that version number and content.
5. Commit only if the update and history insert both succeed; otherwise roll back.
6. If the expected lock version does not match, reject the conflicting update and let the application handle the conflict.
7. For an unchanged autosave after version 1, do not increment versions or insert history. Confirm the owner-scoped row still has the expected lock version under the same transaction; a mismatch is a conflict. The initial save at version zero is special: it creates version 1 even when content remains the default empty string.

Illustrative conditional update for a content-changing save or the first save (parameters shown symbolically):

```sql
UPDATE transcripts
SET current_text = :new_content,
    current_version = current_version + 1,
    lock_version = lock_version + 1,
    updated_at = NOW()
WHERE id = :transcript_id
  AND user_id = :owner_id
  AND lock_version = :expected_lock_version
  AND (current_version = 0 OR current_text IS DISTINCT FROM :new_content)
RETURNING current_version, lock_version;
```

If a row is returned, insert `transcript_versions` using the returned version and commit both operations together. If no row is returned, distinguish a same-content no-op from a stale lock, missing transcript, or wrong owner using an owner-scoped, concurrency-safe read in the transaction. Do not add a database trigger for this behavior; the application transaction is the enforcement boundary.

## Issue 4 — Account token lifecycle and security

These are finalized application/service requirements; no arbitrary token expiry durations are encoded in the schema.

### Email verification tokens

- Generate cryptographically secure random tokens and store only token hashes.
- Serialize issuance for a user (for example, by locking the user row), mark prior unused verification tokens as used/invalidated, then insert the new token so only the latest issued unused token can be valid.
- Validate that `used_at` is null and `expires_at` is in the future.
- Consume atomically with a conditional update requiring the token to remain unused and unexpired; concurrent reuse must fail.

### Password reset tokens

- Generate cryptographically secure random tokens and store only token hashes.
- Serialize issuance for a user, mark prior unused reset tokens as used/invalidated, then insert the new reset token.
- Validate unused status and expiry.
- Consume transactionally with the password update, preventing concurrent reuse.

### Refresh tokens

- Allow multiple active sessions per user; do not add a one-active-token-per-user constraint.
- Give each login session its own `family_id`; rotate a refresh token after successful use and store only token hashes.
- Atomically consume/rotate tokens. If a previously rotated or revoked token is reused, detect it and revoke the affected token family in the same transaction.
- Exact expiration durations remain application configuration.

## Issue 5 — Processing job state consistency

The existing enum values and schema checks are preserved. The application/service must enforce allowed transitions using conditional updates or equivalent concurrency-safe logic; a row check cannot enforce a transition based on the previous state.

| Current state | Allowed next state(s) |
| --- | --- |
| `PENDING` | `DISPATCHING`, `CANCELLED` |
| `DISPATCHING` | `PROCESSING`, `PENDING`, `FAILED`, `CANCEL_REQUESTED`, `CANCELLED` |
| `PROCESSING` | `COMPLETED`, `FAILED`, `CANCEL_REQUESTED` |
| `CANCEL_REQUESTED` | `CANCELLED` |
| `FAILED` | `PENDING` only for an eligible retry |
| `COMPLETED` | None |
| `CANCELLED` | None |

Additional application/service requirements:

- Cancellation and completion must race through conditional state transitions. If cancellation wins, a worker cannot subsequently mark the job completed; if completion wins, a later cancellation cannot change it.
- Retry only when the failure category is retryable and `retry_count < max_retries`. Increment retry count consistently for retry attempts and set `next_retry_at` for scheduled retries.
- Maintain `lease_expires_at` while processing and safely recover expired leases so abandoned work does not remain stuck.
- Keep progress within 0–100; successful completion sets it to 100. The existing check enforces the range, while the success rule is application behavior.
- Set `started_at` on the first transition into `PROCESSING` and preserve it across retries as the time processing first began.
- Set `completed_at` when entering `COMPLETED`, `FAILED`, or `CANCELLED`; keep it null while active or pending. Clear it when an eligible `FAILED` job is reopened to `PENDING` for retry.
- Terminal jobs cannot be reopened except by the permitted eligible `FAILED` → `PENDING` retry transition.

These state-transition and race rules have not been implemented in an application service.

## Issue 6 — Administrative audit references

- **Decision:** Keep `admin_audit_logs.actor_user_id`, `target_user_id`, and `target_job_id` without foreign keys.
- **Reason:** Audit records must survive deletion of referenced users and jobs. These UUIDs are historical references and may no longer resolve to live records.
- Existing audit indexes and the JSONB details-object constraint remain unchanged.
- Application permissions must restrict audit-log access and modification/deletion. Authorization behavior is not implemented here.

## Issue 7 — Durable audio storage cleanup

### Schema change

Added `audio_cleanup_task_status` and `audio_cleanup_tasks`. The task stores a historical audio UUID and storage key, has a unique storage-key constraint for idempotency, retry/lease/error fields, timestamps, checks, and partial indexes for due pending work and expired processing leases. Its `audio_file_id` intentionally has no foreign key, and the table has no foreign keys to audio, transcript, or user records.

Added `trg_audio_files_enqueue_cleanup_before_delete`, a `BEFORE DELETE` trigger on `audio_files`. For rows not already marked `DELETED`, the trigger inserts the historical audio ID and storage key into the cleanup outbox with `ON CONFLICT (storage_key) DO NOTHING`. Thus an explicit audio deletion or a user/transcript cascade queues cleanup in the same database transaction before the audio row disappears. A row already marked `DELETED` does not enqueue a task.

Every uploaded audio object must receive a globally unique storage key that is never reused, even after its audio row is deleted or its cleanup task completes. The upload/storage service is responsible for generating a fresh key for every object. This invariant is necessary because the cleanup task's unique `storage_key` constraint and `ON CONFLICT DO NOTHING` provide idempotency; reuse could make a different object's cleanup request conflict with an earlier task and be suppressed.

The schema default `max_attempts = 3` is configurable and is not a finalized runtime retry policy. The worker's effective retry limit and backoff remain runtime configuration.

### Finalized cleanup lifecycle requirements

1. A cleanup request creates or reuses the durable task and marks a surviving audio row `DELETE_PENDING` in one database transaction.
2. A worker safely claims a due pending task and sets/renews its lease.
3. The worker deletes the external object using the saved `storage_key`; deletion is idempotent and an already-missing object counts as success.
4. On success, mark the task `COMPLETED`; if the audio row still exists, set it to `DELETED` and set `deleted_at`.
5. On failure, record the error and attempt count, then schedule a retry with backoff.
6. When attempts are exhausted, mark the task `FAILED`; if the audio row still exists, mark it `DELETE_FAILED`.
7. Support controlled manual retry of failed cleanup tasks.

The trigger and table structure were validated against PostgreSQL 16.16, including all seven database-level cleanup scenarios. No cleanup worker, external storage deletion, backoff, or manual retry service has been implemented or tested. The configurable schema default `max_attempts = 3` is not a finalized runtime retry policy.

## Issue 8 — Quiz correctness rules

- **Decision:** Version 1 supports single-answer multiple-choice questions only; multi-select is out of scope.
- Application/service validation before saving or publishing must require 2–6 options per question, exactly one correct option, nonempty question text, and nonempty option text.
- The schema's existing text checks reject blank-after-trim question/option values. The cross-row option-count and exactly-one-correct rules remain application-level validation because ordinary row-level `CHECK` constraints cannot enforce them.
- `is_correct BOOLEAN` and existing quiz constraints remain unchanged. The two redundant explicit indexes were removed while their unique constraints remain.

## Separate proposed transcript search addition

The supplied text labels this as “a possible starting point”; it remains separate from the reviewed schema and is not adopted:

```sql
ALTER TABLE transcripts
    ADD COLUMN search_vector TSVECTOR;

CREATE INDEX idx_transcripts_search
    ON transcripts
    USING GIN (search_vector);
```

Its text source, language configuration, and maintenance approach remain undecided.

## Other open design inputs

The following questions are outside finalized Issues 1–8 and remain unresolved:

- Role assignment, initial administrator provisioning, and role-name mutability.
- Email canonicalization policy beyond the existing case-insensitive uniqueness index.
- `updated_at` maintenance behavior for tables without an application-managed update policy.
- Whether `AI_QA` payload shape is fully represented by `ai_outputs.content`.
- Soft-delete visibility/retention semantics for transcripts and related records.
- Supported PostgreSQL version for `gen_random_uuid()` and deployment configuration.
- Runtime compatibility and service/API contracts remain subject to the separately supplied application designs.
