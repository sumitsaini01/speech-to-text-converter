-- Reviewed PostgreSQL schema reflecting finalized database decisions Issues 1-8.
-- Executed successfully against PostgreSQL 16.16. Structural catalog verification
-- and all seven audio-cleanup trigger scenarios passed. Not yet converted into a migration.

-- Enumerated types
CREATE TYPE account_status AS ENUM (
    'PENDING_VERIFICATION',
    'ACTIVE',
    'DISABLED',
    'DELETION_PENDING',
    'DELETED'
);

CREATE TYPE transcript_source_type AS ENUM (
    'LIVE',
    'UPLOAD',
    'MANUAL'
);

CREATE TYPE transcript_change_type AS ENUM (
    'INITIAL_TRANSCRIPTION',
    'MANUAL_EDIT',
    'RESTORE',
    'AI_CORRECTION',
    'IMPORT'
);

CREATE TYPE audio_retention_preference AS ENUM (
    'KEEP',
    'DELETE_AFTER_TRANSCRIPTION'
);

CREATE TYPE audio_file_status AS ENUM (
    'UPLOADED',
    'AVAILABLE',
    'DELETE_PENDING',
    'DELETED',
    'DELETE_FAILED'
);

CREATE TYPE audio_cleanup_task_status AS ENUM (
    'PENDING',
    'PROCESSING',
    'COMPLETED',
    'FAILED'
);

CREATE TYPE processing_job_type AS ENUM (
    'TRANSCRIPTION',
    'AI_SUMMARY',
    'AI_NOTES',
    'AI_QUIZ',
    'AI_QA',
    'AI_CORRECTION'
);

CREATE TYPE processing_job_status AS ENUM (
    'PENDING',
    'DISPATCHING',
    'PROCESSING',
    'COMPLETED',
    'FAILED',
    'CANCEL_REQUESTED',
    'CANCELLED'
);

CREATE TYPE processing_failure_category AS ENUM (
    'VALIDATION',
    'TRANSIENT',
    'PERMANENT',
    'RESOURCE_LIMIT',
    'DEPENDENCY_UNAVAILABLE',
    'UNKNOWN'
);

CREATE TYPE ai_output_type AS ENUM (
    'SUMMARY',
    'NOTES',
    'QUIZ',
    'QA',
    'CORRECTION'
);

-- Users and roles
CREATE TABLE users (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name VARCHAR(120) NOT NULL,
    email VARCHAR(320) NOT NULL,
    password_hash VARCHAR(255) NOT NULL,
    email_verified_at TIMESTAMPTZ,
    account_status account_status NOT NULL DEFAULT 'PENDING_VERIFICATION',
    token_version INTEGER NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_users_name CHECK (LENGTH(TRIM(name)) > 0),
    CONSTRAINT chk_users_token_version CHECK (token_version >= 0)
);

CREATE UNIQUE INDEX uq_users_email_lower
    ON users (LOWER(email));

CREATE INDEX idx_users_account_status
    ON users (account_status);

CREATE INDEX idx_users_created_at
    ON users (created_at DESC);

CREATE TABLE roles (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name VARCHAR(30) NOT NULL UNIQUE,
    description VARCHAR(255)
);

INSERT INTO roles (name, description)
VALUES
    ('STUDENT', 'Standard application user'),
    ('ADMIN', 'Application administrator');

CREATE TABLE user_roles (
    user_id UUID NOT NULL,
    role_id UUID NOT NULL,
    PRIMARY KEY (user_id, role_id),
    CONSTRAINT fk_user_roles_user
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE CASCADE,
    CONSTRAINT fk_user_roles_role
        FOREIGN KEY (role_id)
        REFERENCES roles(id)
        ON DELETE RESTRICT
);

CREATE INDEX idx_user_roles_role_id
    ON user_roles (role_id);

CREATE TABLE user_preferences (
    user_id UUID PRIMARY KEY,
    preferred_language VARCHAR(35),
    preferred_ai_language VARCHAR(35),
    theme VARCHAR(20) NOT NULL DEFAULT 'SYSTEM',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT fk_user_preferences_user
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE CASCADE,
    CONSTRAINT chk_user_preferences_theme
        CHECK (theme IN ('LIGHT', 'DARK', 'SYSTEM'))
);

-- Account tokens
CREATE TABLE email_verification_tokens (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL,
    token_hash VARCHAR(255) NOT NULL UNIQUE,
    expires_at TIMESTAMPTZ NOT NULL,
    used_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT fk_email_verification_user
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE CASCADE
);

CREATE INDEX idx_email_verification_user
    ON email_verification_tokens (user_id);

CREATE INDEX idx_email_verification_expiry
    ON email_verification_tokens (expires_at);

CREATE TABLE refresh_tokens (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL,
    token_hash VARCHAR(255) NOT NULL UNIQUE,
    family_id UUID NOT NULL DEFAULT gen_random_uuid(),
    replaced_by_token_id UUID,
    expires_at TIMESTAMPTZ NOT NULL,
    revoked_at TIMESTAMPTZ,
    revoked_reason VARCHAR(30),
    last_used_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT fk_refresh_tokens_user
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE CASCADE,
    CONSTRAINT fk_refresh_tokens_replaced_by
        FOREIGN KEY (replaced_by_token_id)
        REFERENCES refresh_tokens(id)
        ON DELETE SET NULL,
    CONSTRAINT chk_refresh_token_revoked_reason
        CHECK (
            revoked_reason IS NULL OR revoked_reason IN (
                'LOGOUT',
                'ROTATED',
                'PASSWORD_RESET',
                'PASSWORD_CHANGE',
                'ACCOUNT_DISABLED',
                'TOKEN_REUSE_DETECTED',
                'ADMIN_REVOCATION'
            )
        )
);

CREATE INDEX idx_refresh_tokens_user
    ON refresh_tokens (user_id);

CREATE INDEX idx_refresh_tokens_family
    ON refresh_tokens (family_id);

CREATE INDEX idx_refresh_tokens_expiry
    ON refresh_tokens (expires_at);

CREATE INDEX idx_refresh_tokens_active_user
    ON refresh_tokens (user_id, expires_at)
    WHERE revoked_at IS NULL;

CREATE TABLE password_reset_tokens (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL,
    token_hash VARCHAR(255) NOT NULL UNIQUE,
    expires_at TIMESTAMPTZ NOT NULL,
    used_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT fk_password_reset_user
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE CASCADE
);

CREATE INDEX idx_password_reset_user
    ON password_reset_tokens (user_id);

CREATE INDEX idx_password_reset_expiry
    ON password_reset_tokens (expires_at);

-- Transcripts and version history
CREATE TABLE transcripts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL,
    title VARCHAR(255) NOT NULL,
    original_text TEXT,
    current_text TEXT NOT NULL DEFAULT '',
    current_version INTEGER NOT NULL DEFAULT 0,
    source_type transcript_source_type NOT NULL,
    language VARCHAR(35),
    lock_version BIGINT NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    deleted_at TIMESTAMPTZ,
    CONSTRAINT fk_transcripts_user
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE CASCADE,
    CONSTRAINT uq_transcripts_id_user UNIQUE (id, user_id),
    CONSTRAINT chk_transcripts_current_version CHECK (current_version >= 0),
    CONSTRAINT chk_transcripts_lock_version CHECK (lock_version >= 0),
    CONSTRAINT chk_transcripts_title CHECK (LENGTH(TRIM(title)) > 0)
);

CREATE INDEX idx_transcripts_user_updated_at
    ON transcripts (user_id, updated_at DESC);

CREATE TABLE transcript_versions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    transcript_id UUID NOT NULL,
    version_number INTEGER NOT NULL,
    content TEXT NOT NULL,
    change_type transcript_change_type NOT NULL,
    created_by UUID,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT fk_transcript_versions_transcript
        FOREIGN KEY (transcript_id)
        REFERENCES transcripts(id)
        ON DELETE CASCADE,
    CONSTRAINT fk_transcript_versions_created_by
        FOREIGN KEY (created_by)
        REFERENCES users(id)
        ON DELETE SET NULL,
    CONSTRAINT uq_transcript_version_number UNIQUE (transcript_id, version_number),
    CONSTRAINT chk_transcript_version_number CHECK (version_number >= 1)
);

CREATE INDEX idx_transcript_versions_history
    ON transcript_versions (transcript_id, version_number DESC);

-- Uploaded audio
CREATE TABLE audio_files (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    transcript_id UUID NOT NULL UNIQUE,
    user_id UUID NOT NULL,
    storage_key VARCHAR(1024) NOT NULL UNIQUE,
    original_filename VARCHAR(255),
    file_size BIGINT NOT NULL,
    mime_type VARCHAR(100) NOT NULL,
    checksum_sha256 CHAR(64),
    retention_preference audio_retention_preference
        NOT NULL DEFAULT 'DELETE_AFTER_TRANSCRIPTION',
    status audio_file_status NOT NULL DEFAULT 'UPLOADED',
    cleanup_attempts INTEGER NOT NULL DEFAULT 0,
    last_cleanup_error TEXT,
    deleted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT fk_audio_files_user
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE CASCADE,
    CONSTRAINT fk_audio_files_transcript_owner
        FOREIGN KEY (transcript_id, user_id)
        REFERENCES transcripts(id, user_id)
        ON DELETE CASCADE,
    CONSTRAINT uq_audio_file_identity UNIQUE (id, transcript_id, user_id),
    CONSTRAINT chk_audio_file_size CHECK (file_size > 0),
    CONSTRAINT chk_audio_cleanup_attempts CHECK (cleanup_attempts >= 0)
);

CREATE INDEX idx_audio_files_user
    ON audio_files (user_id);

CREATE INDEX idx_audio_files_cleanup
    ON audio_files (status, updated_at)
    WHERE status IN ('DELETE_PENDING', 'DELETE_FAILED');

-- Durable cleanup tasks intentionally have no foreign keys to application rows.
CREATE TABLE audio_cleanup_tasks (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    audio_file_id UUID NOT NULL,
    storage_key VARCHAR(1024) NOT NULL,
    status audio_cleanup_task_status NOT NULL DEFAULT 'PENDING',
    attempt_count INTEGER NOT NULL DEFAULT 0,
    max_attempts INTEGER NOT NULL DEFAULT 3,
    next_attempt_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    lease_expires_at TIMESTAMPTZ,
    last_error TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    completed_at TIMESTAMPTZ,
    CONSTRAINT uq_audio_cleanup_tasks_storage_key UNIQUE (storage_key),
    CONSTRAINT chk_audio_cleanup_attempt_count CHECK (attempt_count >= 0),
    CONSTRAINT chk_audio_cleanup_max_attempts CHECK (max_attempts > 0),
    CONSTRAINT chk_audio_cleanup_attempt_limit CHECK (attempt_count <= max_attempts),
    CONSTRAINT chk_audio_cleanup_completed_at
        CHECK ((status = 'COMPLETED') = (completed_at IS NOT NULL))
);

CREATE INDEX idx_audio_cleanup_tasks_pending
    ON audio_cleanup_tasks (next_attempt_at, created_at)
    WHERE status = 'PENDING';

CREATE INDEX idx_audio_cleanup_tasks_processing_lease
    ON audio_cleanup_tasks (lease_expires_at)
    WHERE status = 'PROCESSING';

CREATE FUNCTION enqueue_audio_cleanup_before_delete()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.status <> 'DELETED' THEN
        INSERT INTO audio_cleanup_tasks (audio_file_id, storage_key)
        VALUES (OLD.id, OLD.storage_key)
        ON CONFLICT (storage_key) DO NOTHING;
    END IF;

    RETURN OLD;
END;
$$;

CREATE TRIGGER trg_audio_files_enqueue_cleanup_before_delete
    BEFORE DELETE ON audio_files
    FOR EACH ROW
    EXECUTE FUNCTION enqueue_audio_cleanup_before_delete();

-- Asynchronous processing jobs
CREATE TABLE processing_jobs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL,
    transcript_id UUID NOT NULL,
    audio_id UUID,
    parent_job_id UUID,
    job_type processing_job_type NOT NULL,
    status processing_job_status NOT NULL DEFAULT 'PENDING',
    progress SMALLINT NOT NULL DEFAULT 0,
    retry_count INTEGER NOT NULL DEFAULT 0,
    max_retries INTEGER NOT NULL DEFAULT 3,
    idempotency_key UUID NOT NULL UNIQUE,
    external_task_id VARCHAR(255) UNIQUE,
    request_data JSONB NOT NULL DEFAULT '{}'::JSONB,
    error_code VARCHAR(100),
    error_message TEXT,
    failure_category processing_failure_category,
    next_retry_at TIMESTAMPTZ,
    lease_expires_at TIMESTAMPTZ,
    cancel_requested_at TIMESTAMPTZ,
    started_at TIMESTAMPTZ,
    completed_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT fk_processing_jobs_user
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE CASCADE,
    CONSTRAINT fk_processing_jobs_transcript_owner
        FOREIGN KEY (transcript_id, user_id)
        REFERENCES transcripts(id, user_id)
        ON DELETE CASCADE,
    CONSTRAINT fk_processing_jobs_audio
        FOREIGN KEY (audio_id, transcript_id, user_id)
        REFERENCES audio_files(id, transcript_id, user_id)
        ON DELETE NO ACTION
        DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT fk_processing_jobs_parent
        FOREIGN KEY (parent_job_id)
        REFERENCES processing_jobs(id)
        ON DELETE SET NULL,
    CONSTRAINT uq_processing_job_id_transcript UNIQUE (id, transcript_id),
    CONSTRAINT chk_processing_progress CHECK (progress BETWEEN 0 AND 100),
    CONSTRAINT chk_processing_retry_count CHECK (retry_count >= 0),
    CONSTRAINT chk_processing_max_retries CHECK (max_retries >= 0),
    CONSTRAINT chk_processing_request_object
        CHECK (JSONB_TYPEOF(request_data) = 'object'),
    CONSTRAINT chk_processing_parent_not_self
        CHECK (parent_job_id IS NULL OR parent_job_id <> id)
);

CREATE INDEX idx_processing_jobs_user
    ON processing_jobs (user_id, created_at DESC);

CREATE INDEX idx_processing_jobs_transcript
    ON processing_jobs (transcript_id, created_at DESC);

CREATE INDEX idx_processing_jobs_pending
    ON processing_jobs (next_retry_at, created_at)
    WHERE status = 'PENDING';

CREATE INDEX idx_processing_jobs_active
    ON processing_jobs (status, lease_expires_at)
    WHERE status IN ('DISPATCHING', 'PROCESSING', 'CANCEL_REQUESTED');

CREATE INDEX idx_processing_jobs_parent
    ON processing_jobs (parent_job_id);

CREATE INDEX idx_processing_jobs_type_status
    ON processing_jobs (job_type, status);

-- AI-generated outputs are stored separately from transcript text.
CREATE TABLE ai_outputs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    transcript_id UUID NOT NULL,
    job_id UUID NOT NULL UNIQUE,
    output_type ai_output_type NOT NULL,
    output_language VARCHAR(35) NOT NULL,
    source_version_number INTEGER NOT NULL,
    source_text_hash CHAR(64) NOT NULL,
    model_name VARCHAR(150),
    prompt_version VARCHAR(100),
    content JSONB NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT fk_ai_outputs_transcript
        FOREIGN KEY (transcript_id)
        REFERENCES transcripts(id)
        ON DELETE CASCADE,
    CONSTRAINT fk_ai_outputs_job_transcript
        FOREIGN KEY (job_id, transcript_id)
        REFERENCES processing_jobs(id, transcript_id)
        ON DELETE CASCADE,
    CONSTRAINT chk_ai_output_source_version CHECK (source_version_number >= 1),
    CONSTRAINT chk_ai_output_content_object
        CHECK (JSONB_TYPEOF(content) = 'object')
);

CREATE INDEX idx_ai_outputs_transcript_history
    ON ai_outputs (transcript_id, created_at DESC);

CREATE INDEX idx_ai_outputs_type
    ON ai_outputs (transcript_id, output_type);

CREATE INDEX idx_ai_outputs_source_version
    ON ai_outputs (transcript_id, source_version_number);

-- Quiz details
CREATE TABLE quiz_questions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    ai_output_id UUID NOT NULL,
    question_text TEXT NOT NULL,
    explanation TEXT,
    question_order INTEGER NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT fk_quiz_questions_ai_output
        FOREIGN KEY (ai_output_id)
        REFERENCES ai_outputs(id)
        ON DELETE CASCADE,
    CONSTRAINT uq_quiz_question_order UNIQUE (ai_output_id, question_order),
    CONSTRAINT chk_quiz_question_order CHECK (question_order >= 1),
    CONSTRAINT chk_quiz_question_text CHECK (LENGTH(TRIM(question_text)) > 0)
);

CREATE TABLE quiz_options (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    question_id UUID NOT NULL,
    option_text TEXT NOT NULL,
    is_correct BOOLEAN NOT NULL DEFAULT FALSE,
    option_order INTEGER NOT NULL,
    CONSTRAINT fk_quiz_options_question
        FOREIGN KEY (question_id)
        REFERENCES quiz_questions(id)
        ON DELETE CASCADE,
    CONSTRAINT uq_quiz_option_order UNIQUE (question_id, option_order),
    CONSTRAINT chk_quiz_option_order CHECK (option_order >= 1),
    CONSTRAINT chk_quiz_option_text CHECK (LENGTH(TRIM(option_text)) > 0)
);

-- Administrative audit trail
CREATE TABLE admin_audit_logs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    actor_user_id UUID NOT NULL,
    action_type VARCHAR(80) NOT NULL,
    target_user_id UUID,
    target_job_id UUID,
    details JSONB NOT NULL DEFAULT '{}'::JSONB,
    ip_address INET,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_admin_audit_details
        CHECK (JSONB_TYPEOF(details) = 'object')
);

CREATE INDEX idx_admin_audit_actor
    ON admin_audit_logs (actor_user_id, created_at DESC);

CREATE INDEX idx_admin_audit_target_user
    ON admin_audit_logs (target_user_id, created_at DESC);

CREATE INDEX idx_admin_audit_target_job
    ON admin_audit_logs (target_job_id);

CREATE INDEX idx_admin_audit_action
    ON admin_audit_logs (action_type, created_at DESC);
