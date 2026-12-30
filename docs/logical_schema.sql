-- Logical schema for the Sample Management System
-- PostgreSQL dialect, compatible with psycopg2

CREATE EXTENSION IF NOT EXISTS "pgcrypto";  -- for UUID generation

-- 1. Subjects (human participants)
CREATE TABLE subject (
    subject_id      UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    subject_code    TEXT NOT NULL UNIQUE,   -- e.g. C835449-957942
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
    -- future demographic columns can be added here
);

-- 2. Projects (studies)
CREATE TABLE project (
    project_id      UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    project_name    TEXT NOT NULL UNIQUE,
    description     TEXT,
    lead_pi         TEXT,
    start_date      DATE,
    end_date        DATE
);

-- 3. Platforms (data‑generation technology)
CREATE TABLE platform (
    platform_id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    platform_name         TEXT NOT NULL UNIQUE,
    technology_type       TEXT,
    vendor                TEXT,
    reference_genome      TEXT,
    annotation_version    TEXT
);

-- 4. Specimens (primary collection)
CREATE TABLE specimen (
    specimen_id     UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    subject_id      UUID NOT NULL REFERENCES subject(subject_id) ON DELETE CASCADE,
    collection_date TIMESTAMPTZ,
    site            TEXT,
    location        TEXT,
    folder          TEXT,
    redcap_event    TEXT,
    replicate       INT,
    legacy_specimen_id TEXT   -- optional trace column
);

-- 5. Aliquots (sub‑portions of a specimen)
CREATE TABLE aliquot (
    aliquot_id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    specimen_id         UUID NOT NULL REFERENCES specimen(specimen_id) ON DELETE CASCADE,
    amount              NUMERIC,
    units               TEXT,
    freeze_thaw_count   INT,
    storage_unit        TEXT,
    storage_row         TEXT,
    storage_col         TEXT,
    storage_location    TEXT,
    is_aliquot          BOOLEAN NOT NULL DEFAULT TRUE,
    aliquot_total_amount NUMERIC,
    aliquot_created_count INT,
    legacy_aliquot_id   TEXT   -- optional trace column
);

-- 6. Samples (business view linking Specimen/ Aliquot to Project & Platform)
CREATE TABLE sample (
    sample_id       UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    aliquot_id      UUID REFERENCES aliquot(aliquot_id) ON DELETE SET NULL,
    specimen_id     UUID REFERENCES specimen(specimen_id) ON DELETE SET NULL,
    project_id      UUID NOT NULL REFERENCES project(project_id) ON DELETE RESTRICT,
    platform_id     UUID NOT NULL REFERENCES platform(platform_id) ON DELETE RESTRICT,
    status          TEXT,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_by      TEXT,
    checked_out     BOOLEAN DEFAULT FALSE,
    checked_out_by  TEXT,
    legacy_sample_id TEXT   -- keep original “Sample ID” for traceability
);

-- 7. Jobs (processing runs)
CREATE TABLE job (
    job_id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    sample_id       UUID REFERENCES sample(sample_id) ON DELETE SET NULL,
    aliquot_id      UUID REFERENCES aliquot(aliquot_id) ON DELETE SET NULL,
    pipeline_name   TEXT,
    status          TEXT,
    start_time      TIMESTAMPTZ,
    end_time        TIMESTAMPTZ,
    parameters      JSONB,
    result_uri      TEXT,
    log_uri         TEXT
);

-- 8. File references (optional, for raw data files produced by a job)
CREATE TABLE file_reference (
    file_id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    job_id          UUID NOT NULL REFERENCES job(job_id) ON DELETE CASCADE,
    uri             TEXT NOT NULL,
    file_type       TEXT,
    checksum        TEXT,
    size_bytes      BIGINT
);

-- 9. Audit log (captures INSERT/UPDATE/DELETE on core entities)
CREATE TABLE audit_log (
    log_id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    entity_type     TEXT NOT NULL,   -- e.g. 'subject', 'specimen', 'aliquot', 'sample', 'job'
    entity_id       UUID NOT NULL,
    action          TEXT NOT NULL,   -- INSERT, UPDATE, DELETE
    performed_by    TEXT,
    performed_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    details         JSONB           -- snapshot of changed fields or full row
);

-- Indexes for quick look‑ups on legacy identifiers
CREATE UNIQUE INDEX idx_subject_code ON subject(subject_code);
CREATE UNIQUE INDEX idx_specimen_legacy ON specimen(legacy_specimen_id) WHERE legacy_specimen_id IS NOT NULL;
CREATE UNIQUE INDEX idx_aliquot_legacy ON aliquot(legacy_aliquot_id) WHERE legacy_aliquot_id IS NOT NULL;
CREATE UNIQUE INDEX idx_sample_legacy ON sample(legacy_sample_id) WHERE legacy_sample_id IS NOT NULL;
