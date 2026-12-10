-- =============================================================================
-- 0004_supervisor.sql
-- Role: supervisor (site supervisor portal - /supervisor/*)
-- Depends on: 0001_common.sql only.
--
--   Replaces JSON files:
--     data/tenants/tenant_delays.json, tenant_delay_messages.json,
--     tenant_timelines.json (milestones), tenant_photos.json,
--     tenant_documents.json, supervisor profile / certifications data
-- =============================================================================

BEGIN;

-- -----------------------------------------------------------------------------
-- Supervisor profile & certifications
-- -----------------------------------------------------------------------------
CREATE TABLE supervisor_profiles (
                                     user_id              uuid PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
                                     employee_id          text,
                                     office_branch        text,
                                     years_of_experience  smallint CHECK (years_of_experience >= 0),
                                     expertise            text[] NOT NULL DEFAULT '{}',
                                     availability         text NOT NULL DEFAULT 'Available'
                                         CHECK (availability IN ('Available', 'Onsite', 'Leave')),
                                     site_preferences     jsonb,
                                     updated_at           timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_supervisor_profiles_availability ON supervisor_profiles (availability);
SELECT attach_updated_at_trigger('supervisor_profiles');

CREATE TABLE supervisor_certifications (
                                           id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                                           user_id       uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                                           name          text NOT NULL,
                                           license_no    text,
                                           issued_date   date,
                                           expiry_date   date,
                                           status        text NOT NULL DEFAULT 'PENDING'
                                               CHECK (status IN ('VERIFIED', 'ACTIVE', 'EXPIRED', 'PENDING')),
                                           file_name     text,
                                           storage_path  text,                 -- store files in object storage, not base64 in rows
                                           created_at    timestamptz NOT NULL DEFAULT now(),
                                           CONSTRAINT certifications_expiry_after_issue
                                               CHECK (expiry_date IS NULL OR issued_date IS NULL OR expiry_date >= issued_date)
);
CREATE INDEX idx_supervisor_certifications_user ON supervisor_certifications (user_id);
-- "expiring soon" checks
CREATE INDEX idx_supervisor_certifications_expiry ON supervisor_certifications (expiry_date)
    WHERE status <> 'EXPIRED';

-- -----------------------------------------------------------------------------
-- Timeline milestones (inspections, approvals, deliveries per stage)
-- -----------------------------------------------------------------------------
CREATE TABLE project_milestones (
                                    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                                    stage_id    uuid NOT NULL REFERENCES project_stages(id) ON DELETE CASCADE,
                                    name        text NOT NULL,
                                    type        text NOT NULL CHECK (type IN ('inspection', 'approval', 'delivery', 'delay')),
                                    status      text NOT NULL DEFAULT 'scheduled' CHECK (status IN ('completed', 'pending', 'scheduled')),
                                    due_date    date,
                                    created_by  uuid REFERENCES users(id) ON DELETE SET NULL
);
CREATE INDEX idx_project_milestones_stage_date ON project_milestones (stage_id, due_date);

-- -----------------------------------------------------------------------------
-- Delays and the customer messages sent about them
-- -----------------------------------------------------------------------------
CREATE TABLE project_delays (
                                id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                                project_id     uuid NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
                                stage_id       uuid REFERENCES project_stages(id) ON DELETE SET NULL,
                                title          text NOT NULL,
                                reason         text,
                                type           text NOT NULL
                                    CHECK (type IN ('Weather', 'Materials', 'Inspections', 'Permits', 'Machinery', 'Labor', 'Other')),
                                from_date      date NOT NULL,
                                to_date        date NOT NULL,
                                duration_days  integer GENERATED ALWAYS AS (to_date - from_date) STORED,
                                created_by     uuid REFERENCES users(id) ON DELETE SET NULL,
                                logged_at      timestamptz NOT NULL DEFAULT now(),
                                CONSTRAINT delays_valid_range CHECK (to_date >= from_date)
);
CREATE INDEX idx_project_delays_project_from ON project_delays (project_id, from_date DESC);
CREATE INDEX idx_project_delays_type ON project_delays (type);

CREATE TABLE delay_messages (
                                id                 uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                                delay_id           uuid NOT NULL REFERENCES project_delays(id) ON DELETE CASCADE,
                                recipient_user_id  uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                                subject            text NOT NULL,
                                body               text NOT NULL,
                                status             text NOT NULL DEFAULT 'sent' CHECK (status IN ('sent', 'delivered', 'read')),
                                sent_at            timestamptz NOT NULL DEFAULT now(),
                                read_at            timestamptz,
                                sent_by            uuid REFERENCES users(id) ON DELETE SET NULL
);
CREATE INDEX idx_delay_messages_delay ON delay_messages (delay_id);
CREATE INDEX idx_delay_messages_recipient ON delay_messages (recipient_user_id, sent_at DESC);

-- -----------------------------------------------------------------------------
-- Site photos & project documents uploaded by supervisors
-- -----------------------------------------------------------------------------
CREATE TABLE site_photos (
                             id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                             project_id       uuid NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
                             stage_id         uuid REFERENCES project_stages(id) ON DELETE SET NULL,
                             url              text NOT NULL,
                             file_name        text NOT NULL,
                             file_size_bytes  bigint CHECK (file_size_bytes >= 0),
                             label            text,
                             caption          text,
                             uploaded_by      uuid REFERENCES users(id) ON DELETE SET NULL,
                             taken_at         timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_site_photos_project_time ON site_photos (project_id, taken_at DESC);
CREATE INDEX idx_site_photos_stage ON site_photos (stage_id);

CREATE TABLE project_documents (
                                   id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                                   project_id       uuid NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
                                   title            text NOT NULL,
                                   document_type    text,                    -- 'Inspection Certificate', ...
                                   category         text,                    -- 'Report', ...
                                   visibility       text NOT NULL DEFAULT 'customer' CHECK (visibility IN ('customer', 'internal')),
                                   description      text,
                                   file_name        text NOT NULL,
                                   file_type        text,
                                   file_size_bytes  bigint CHECK (file_size_bytes >= 0),
                                   storage_path     text,
                                   uploaded_by      uuid REFERENCES users(id) ON DELETE SET NULL,
                                   updated_at       timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_project_documents_project ON project_documents (project_id, updated_at DESC);
-- what the customer portal lists
CREATE INDEX idx_project_documents_customer_visible ON project_documents (project_id)
    WHERE visibility = 'customer';
SELECT attach_updated_at_trigger('project_documents');

-- -----------------------------------------------------------------------------
-- Functions & views
-- -----------------------------------------------------------------------------

CREATE FUNCTION project_total_delay_days(p_project_id uuid) RETURNS integer
    LANGUAGE sql STABLE AS $$
SELECT COALESCE(sum(duration_days), 0)::integer
FROM project_delays WHERE project_id = p_project_id;
$$;

-- Send a delay notice to every customer on the project: one delay_messages row
-- plus an in-app notification each. Returns the number of customers notified.
CREATE FUNCTION send_delay_notice(p_delay_id uuid, p_subject text, p_body text, p_sender uuid)
    RETURNS integer
    LANGUAGE plpgsql AS $$
DECLARE
v_project uuid;
    v_count   integer;
BEGIN
SELECT project_id INTO v_project FROM project_delays WHERE id = p_delay_id;
IF v_project IS NULL THEN
        RAISE EXCEPTION 'delay % not found', p_delay_id;
END IF;

WITH recipients AS (
    SELECT user_id FROM project_assignments
    WHERE project_id = v_project AND role = 'customer'
    UNION
    SELECT client_user_id FROM projects
    WHERE id = v_project AND client_user_id IS NOT NULL
), sent AS (
INSERT INTO delay_messages (delay_id, recipient_user_id, subject, body, sent_by)
SELECT p_delay_id, user_id, p_subject, p_body, p_sender FROM recipients
                                                                 RETURNING recipient_user_id
    )
SELECT count(notify_user(recipient_user_id, p_subject, p_body, 'Delays',
                         v_project, 'delay', p_delay_id::text))
INTO v_count FROM sent;

RETURN v_count;
END;
$$;

-- Replaces tenant_timelines.json header numbers.
CREATE VIEW project_timeline_summary AS
SELECT
    p.id                                              AS project_id,
    p.progress                                        AS percentage,
    p.start_date,
    p.est_handover                                    AS original_est_completion,
    p.est_handover + d.delay_days                     AS current_projected_completion,
    d.delay_days,
    CASE
        WHEN p.start_date IS NULL OR p.start_date > current_date THEN 'not-started'
        WHEN d.delay_days > 0                                    THEN 'delayed'
        ELSE 'on-track'
        END                                               AS status_flag
FROM projects p
         CROSS JOIN LATERAL (
    SELECT COALESCE(sum(duration_days), 0)::integer AS delay_days
    FROM project_delays WHERE project_id = p.id
        ) d;

-- One row per (supervisor, assigned project) for the supervisor dashboard.
CREATE VIEW supervisor_project_overview AS
SELECT
    a.user_id                                         AS supervisor_id,
    p.id                                              AS project_id,
    p.code,
    p.display_name,
    p.client_name,
    p.address,
    p.status,
    p.progress,
    p.current_stage,
    (SELECT count(*) FROM project_questions q
     WHERE q.project_id = p.id AND q.status = 'PENDING')     AS pending_questions,
    (SELECT count(*) FROM defects df
     WHERE df.project_id = p.id AND df.status <> 'resolved') AS open_defects,
    (SELECT max(occurred_at) FROM project_activities ac
     WHERE ac.project_id = p.id)                              AS last_activity_at
FROM project_assignments a
         JOIN projects p ON p.id = a.project_id
WHERE a.role = 'supervisor';

COMMIT;
