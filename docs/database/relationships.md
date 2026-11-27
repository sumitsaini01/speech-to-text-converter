# Foreign-Key Relationships

This document lists the foreign keys present in the reviewed schema. Delete actions and deferrability are included where specified. Nullable foreign-key columns can be null unless another constraint changes that behavior.

| Constraint | Child column(s) | Parent | Delete behavior / notes |
| --- | --- | --- | --- |
| `fk_user_roles_user` | `user_roles.user_id` | `users.id` | `ON DELETE CASCADE` |
| `fk_user_roles_role` | `user_roles.role_id` | `roles.id` | `ON DELETE RESTRICT` |
| `fk_user_preferences_user` | `user_preferences.user_id` | `users.id` | `ON DELETE CASCADE`; user ID is also the preference table primary key. |
| `fk_email_verification_user` | `email_verification_tokens.user_id` | `users.id` | `ON DELETE CASCADE` |
| `fk_refresh_tokens_user` | `refresh_tokens.user_id` | `users.id` | `ON DELETE CASCADE` |
| `fk_refresh_tokens_replaced_by` | `refresh_tokens.replaced_by_token_id` | `refresh_tokens.id` | `ON DELETE SET NULL`; self-reference for token replacement. |
| `fk_password_reset_user` | `password_reset_tokens.user_id` | `users.id` | `ON DELETE CASCADE` |
| `fk_transcripts_user` | `transcripts.user_id` | `users.id` | `ON DELETE CASCADE` |
| `fk_transcript_versions_transcript` | `transcript_versions.transcript_id` | `transcripts.id` | `ON DELETE CASCADE` |
| `fk_transcript_versions_created_by` | `transcript_versions.created_by` | `users.id` | `ON DELETE SET NULL` |
| `fk_audio_files_user` | `audio_files.user_id` | `users.id` | `ON DELETE CASCADE` |
| `fk_audio_files_transcript_owner` | `(audio_files.transcript_id, audio_files.user_id)` | `transcripts.(id, user_id)` | `ON DELETE CASCADE`; enforces that audio and transcript share an owner. |
| `fk_processing_jobs_user` | `processing_jobs.user_id` | `users.id` | `ON DELETE CASCADE` |
| `fk_processing_jobs_transcript_owner` | `(processing_jobs.transcript_id, processing_jobs.user_id)` | `transcripts.(id, user_id)` | `ON DELETE CASCADE`; enforces same transcript owner. |
| `fk_processing_jobs_audio` | `(processing_jobs.audio_id, processing_jobs.transcript_id, processing_jobs.user_id)` | `audio_files.(id, transcript_id, user_id)` | `ON DELETE NO ACTION DEFERRABLE INITIALLY DEFERRED`; audio ID is nullable. |
| `fk_processing_jobs_parent` | `processing_jobs.parent_job_id` | `processing_jobs.id` | `ON DELETE SET NULL`; self-reference for parent/child jobs. |
| `fk_ai_outputs_transcript` | `ai_outputs.transcript_id` | `transcripts.id` | `ON DELETE CASCADE` |
| `fk_ai_outputs_job_transcript` | `(ai_outputs.job_id, ai_outputs.transcript_id)` | `processing_jobs.(id, transcript_id)` | `ON DELETE CASCADE`; ensures job belongs to the same transcript. |
| `fk_quiz_questions_ai_output` | `quiz_questions.ai_output_id` | `ai_outputs.id` | `ON DELETE CASCADE` |
| `fk_quiz_options_question` | `quiz_options.question_id` | `quiz_questions.id` | `ON DELETE CASCADE` |

## Relationship cardinality implied by constraints

- A user can have multiple roles and each role can be assigned to multiple users; `user_roles` makes each user/role pair unique.
- A user can have at most one `user_preferences` row because `user_id` is the primary key.
- A transcript can have at most one `audio_files` row because `audio_files.transcript_id` is unique.
- A transcript can have many versions, jobs, and AI outputs, subject to each table's constraints.
- An AI output can have multiple quiz questions; each question can have multiple options.
- A processing job may reference a parent job and may be referenced by an AI output. `ai_outputs.job_id` is unique, so a job can be associated with at most one AI output.

## Historical references without declared foreign keys

`admin_audit_logs.actor_user_id`, `target_user_id`, and `target_job_id` are UUID columns with indexes but no foreign-key constraints. They are intentionally historical references so audit records survive deletion of referenced users and processing jobs. They may no longer resolve to live rows. Application permissions must restrict audit log access and modification/deletion.

`audio_cleanup_tasks.audio_file_id` is also a historical UUID without a foreign key. `audio_cleanup_tasks` has no foreign key to `audio_files`, `transcripts`, or `users`; this is intentional so a pending or retryable external-object deletion task survives deletion of those application records.

## Audio deletion and durable cleanup

The `trg_audio_files_enqueue_cleanup_before_delete` trigger runs before an `audio_files` row is deleted, including a deletion caused by the existing user/transcript cascade. Unless the row is already marked `DELETED`, it inserts a cleanup task carrying the old audio UUID and storage key. The unique `storage_key` constraint and `ON CONFLICT DO NOTHING` make scheduling idempotent for that object. Trigger insertion participates in the same transaction as deletion, while the task has no parent foreign key and remains after the audio row is gone. Worker state changes and external storage deletion are application/service responsibilities; see `review-notes.md`.

The upload/storage service must assign every uploaded audio object a globally unique storage key and must never reuse it, including after its audio row is deleted or its cleanup task completes. This lifetime invariant is necessary because the cleanup-task unique constraint reserves a key for idempotent scheduling; reusing it for another object could cause `ON CONFLICT DO NOTHING` to suppress that object's cleanup task. The upload/storage service, rather than this foreign-key relationship, is responsible for generating each new key.
