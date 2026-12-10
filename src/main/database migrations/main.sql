-- =============================================================================
-- 0001_common.sql
-- Shared foundation used by EVERY role (admin, company, company-management,
-- supervisor, customer).
--
--   Replaces JSON files:
--     data/users/users.json, data/users/user_profiles.json,
--     data/users/user_settings.json, data/customer/customerProfiles.json,
--     data/sessions/sessions.json, data/navbar/navbar.json,
--     data/notifications/notiffications.json, data/tenants/tenants.json,
--     data/tenants/tenant_assignments.json, data/tenants/tenant_stages.json,
--     data/tenants/tenant_activities.json, data/tenants/tenant_questions.json,
--     data/company/companyDefects.json + tenant_warranty.json "defects"
--
-- Rule of thumb: a table lives here when more than one role reads AND writes
-- it. Every role-specific migration (0002+) depends only on this file.
--
-- Status / role values deliberately keep the exact strings the app already
-- uses in the JSON files, so the data layer can switch without value mapping.
-- =============================================================================

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgcrypto;   -- gen_random_uuid()
CREATE EXTENSION IF NOT EXISTS citext;     -- case-insensitive emails

-- -----------------------------------------------------------------------------
-- Types
-- -----------------------------------------------------------------------------
CREATE TYPE user_role AS ENUM (
    'admin',
    'company',
    'company-management',
    'supervisor',
    'customer'
);

CREATE TYPE user_status AS ENUM ('Active', 'Pending', 'Suspended');

-- -----------------------------------------------------------------------------
-- Shared functions
-- -----------------------------------------------------------------------------

-- Keeps updated_at current on every UPDATE.
CREATE FUNCTION set_updated_at() RETURNS trigger
    LANGUAGE plpgsql AS $$
BEGIN
    NEW.updated_at := now();
RETURN NEW;
END;
$$;

-- Helper so every migration can add the updated_at trigger in one line:
--   SELECT attach_updated_at_trigger('my_table');
CREATE FUNCTION attach_updated_at_trigger(target regclass) RETURNS void
    LANGUAGE plpgsql AS $$
BEGIN
EXECUTE format(
        'CREATE TRIGGER trg_%s_updated_at BEFORE UPDATE ON %s
         FOR EACH ROW EXECUTE FUNCTION set_updated_at()',
        replace(target::text, '.', '_'), target
        );
END;
$$;

-- -----------------------------------------------------------------------------
-- Companies (the organisation every non-admin user belongs to)
-- Detailed profile / branding live in 0002_company.sql.
-- -----------------------------------------------------------------------------
CREATE TABLE companies (
                           id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                           name        text NOT NULL,
                           abn         text,
                           is_active   boolean NOT NULL DEFAULT true,
                           created_at  timestamptz NOT NULL DEFAULT now(),
                           updated_at  timestamptz NOT NULL DEFAULT now()
);
SELECT attach_updated_at_trigger('companies');

-- -----------------------------------------------------------------------------
-- Users / auth
-- -----------------------------------------------------------------------------
CREATE TABLE users (
                       id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                       company_id       uuid REFERENCES companies(id) ON DELETE CASCADE,
                       username         text NOT NULL,
                       email            citext NOT NULL UNIQUE,
    -- users.json currently stores plaintext passwords: store a hash here
    -- (bcrypt/argon2), never the raw value. Nullable for SSO-only accounts.
                       password_hash    text,
                       external_subject text UNIQUE,          -- WSO2 / Asgardeo "sub" claim
                       role             user_role NOT NULL,
                       status           user_status NOT NULL DEFAULT 'Pending',
                       last_active_at   timestamptz,
                       created_at       timestamptz NOT NULL DEFAULT now(),
                       updated_at       timestamptz NOT NULL DEFAULT now(),
    -- every role except platform admin is scoped to a company
                       CONSTRAINT users_company_required
                           CHECK (role = 'admin' OR company_id IS NOT NULL)
);
CREATE INDEX idx_users_company_role ON users (company_id, role);
CREATE INDEX idx_users_status_not_active ON users (status) WHERE status <> 'Active';
SELECT attach_updated_at_trigger('users');

CREATE TABLE sessions (
                          id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                          user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                          created_at  timestamptz NOT NULL DEFAULT now(),
                          expires_at  timestamptz NOT NULL,
                          revoked_at  timestamptz,
                          ip_address  inet,
                          user_agent  text,
                          CONSTRAINT sessions_expiry_after_creation CHECK (expires_at > created_at)
);
CREATE INDEX idx_sessions_user ON sessions (user_id);
CREATE INDEX idx_sessions_expires ON sessions (expires_at);

-- Profile data shared by all roles (merges user_profiles.json and
-- customerProfiles.json, which hold the same fields).
CREATE TABLE user_profiles (
                               user_id             uuid PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
                               full_name           text NOT NULL,
                               phone               text,
                               avatar_url          text,
                               avatar_bg           text,
                               home_address        text,
                               city                text,
                               state               text,
                               postal_code         text,
                               country             text DEFAULT 'Australia',
                               preferred_language  text NOT NULL DEFAULT 'English',
                               timezone            text NOT NULL DEFAULT 'Australia/Melbourne',
                               password_updated_at timestamptz,
                               updated_at          timestamptz NOT NULL DEFAULT now()
);
SELECT attach_updated_at_trigger('user_profiles');

CREATE TABLE user_linked_accounts (
                                      user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                                      provider   text NOT NULL,                 -- 'google', 'microsoft', ...
                                      connected  boolean NOT NULL DEFAULT false,
                                      email      citext,
                                      linked_at  timestamptz,
                                      PRIMARY KEY (user_id, provider)
);

-- Settings every role has. Role-specific extras (customer privacy/billing,
-- supervisor site preferences) live in the role migrations.
CREATE TABLE user_settings (
                               user_id                  uuid PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
                               language                 text NOT NULL DEFAULT 'English',
                               timezone                 text NOT NULL DEFAULT 'Australia/Melbourne',
                               date_format              text NOT NULL DEFAULT 'DD/MM/YYYY',
                               currency                 text NOT NULL DEFAULT 'AUD',
                               measurement              text NOT NULL DEFAULT 'metric',
                               notify_project_updates   boolean NOT NULL DEFAULT true,
                               notify_invoice_reminders boolean NOT NULL DEFAULT true,
                               channel_in_app           boolean NOT NULL DEFAULT true,
                               channel_email            boolean NOT NULL DEFAULT true,
                               channel_push             boolean NOT NULL DEFAULT false,
                               two_factor_enabled       boolean NOT NULL DEFAULT false,
                               updated_at               timestamptz NOT NULL DEFAULT now()
);
SELECT attach_updated_at_trigger('user_settings');

-- -----------------------------------------------------------------------------
-- Navigation (navbar.json): menu items per role
-- -----------------------------------------------------------------------------
CREATE TABLE navigation_items (
                                  id          serial PRIMARY KEY,
                                  role        user_role NOT NULL,
                                  name        text NOT NULL,
                                  url         text NOT NULL,
                                  icon        text NOT NULL,
                                  sort_order  integer NOT NULL DEFAULT 0,
                                  UNIQUE (role, url)
);
CREATE INDEX idx_navigation_items_role_order ON navigation_items (role, sort_order);

-- -----------------------------------------------------------------------------
-- Projects ("tenants" in the JSON files) and everything about a build that
-- company, supervisor and customer all touch.
-- -----------------------------------------------------------------------------
CREATE TABLE projects (
                          id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                          company_id       uuid NOT NULL REFERENCES companies(id) ON DELETE CASCADE,
                          code             text NOT NULL,               -- e.g. 'tenant-lot-104'
                          display_name     text NOT NULL,
                          client_name      text NOT NULL,
                          client_user_id   uuid REFERENCES users(id) ON DELETE SET NULL,
                          address          text NOT NULL,
                          region           text,                        -- 'VIC', 'WA', ...
                          status           text NOT NULL DEFAULT 'On Track'
                              CHECK (status IN ('On Track', 'Delayed', 'Action Required', 'At Risk', 'Completed')),
                          risk_severity    text CHECK (risk_severity IN ('Low', 'Medium', 'High')),
                          progress         numeric(5,2) NOT NULL DEFAULT 0 CHECK (progress BETWEEN 0 AND 100),
                          current_stage    text,                        -- kept in sync by trigger below
                          start_date       date,
                          est_handover     date,
                          contract_value   numeric(14,2) NOT NULL DEFAULT 0 CHECK (contract_value >= 0),
                          image_gradient   text,
                          created_at       timestamptz NOT NULL DEFAULT now(),
                          updated_at       timestamptz NOT NULL DEFAULT now(),
                          UNIQUE (company_id, code),
                          CONSTRAINT projects_handover_after_start
                              CHECK (est_handover IS NULL OR start_date IS NULL OR est_handover >= start_date)
);
CREATE INDEX idx_projects_company_status ON projects (company_id, status);
CREATE INDEX idx_projects_client_user ON projects (client_user_id);
CREATE INDEX idx_projects_company_region ON projects (company_id, region);
SELECT attach_updated_at_trigger('projects');

-- Which supervisors / customers can see a project (tenant_assignments.json).
CREATE TABLE project_assignments (
                                     id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                                     project_id   uuid NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
                                     user_id      uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                                     role         user_role NOT NULL CHECK (role IN ('supervisor', 'customer')),
                                     assigned_at  timestamptz NOT NULL DEFAULT now(),
                                     UNIQUE (project_id, user_id, role)
);
CREATE INDEX idx_project_assignments_user ON project_assignments (user_id, role);

CREATE TABLE project_stages (
                                id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                                project_id        uuid NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
                                template_stage_id uuid,          -- origin stage template (0002), informational
                                name              text NOT NULL,
                                description       text,
                                position          smallint NOT NULL,
                                weight            numeric(5,2) CHECK (weight IS NULL OR weight >= 0),
                                status            text NOT NULL DEFAULT 'Pending'
                                    CHECK (status IN ('Pending', 'Active', 'Completed')),
    -- finer status used on the supervisor / customer timeline views
                                timeline_status   text
                                    CHECK (timeline_status IN ('upcoming', 'in-progress', 'delayed',
                                                               'completed-on-time', 'completed-late')),
                                progress          numeric(5,2) NOT NULL DEFAULT 0 CHECK (progress BETWEEN 0 AND 100),
                                planned_start     date,
                                planned_end       date,
                                actual_start      date,
                                actual_end        date,
                                is_estimated      boolean NOT NULL DEFAULT true,
                                updated_at        timestamptz NOT NULL DEFAULT now(),
                                UNIQUE (project_id, position)
);
CREATE INDEX idx_project_stages_project_status ON project_stages (project_id, status);
SELECT attach_updated_at_trigger('project_stages');

CREATE TABLE project_stage_checklist_items (
                                               id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                                               stage_id      uuid NOT NULL REFERENCES project_stages(id) ON DELETE CASCADE,
                                               label         text NOT NULL,
                                               position      smallint NOT NULL DEFAULT 0,
                                               completed     boolean NOT NULL DEFAULT false,
                                               completed_at  timestamptz,
                                               completed_by  uuid REFERENCES users(id) ON DELETE SET NULL
);
CREATE INDEX idx_checklist_items_stage ON project_stage_checklist_items (stage_id, position);

-- Activity feed shown to company, supervisor and customer.
CREATE TABLE project_activities (
                                    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                                    project_id   uuid NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
                                    stage_id     uuid REFERENCES project_stages(id) ON DELETE SET NULL,
                                    title        text NOT NULL,
                                    description  text,
                                    type         text NOT NULL DEFAULT 'info' CHECK (type IN ('info', 'success', 'warning')),
                                    created_by   uuid REFERENCES users(id) ON DELETE SET NULL,
                                    occurred_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_project_activities_project_time ON project_activities (project_id, occurred_at DESC);

-- Customer asks, supervisor answers (tenant_questions.json).
CREATE TABLE project_questions (
                                   id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                                   project_id        uuid NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
                                   customer_user_id  uuid REFERENCES users(id) ON DELETE SET NULL,
                                   category          text NOT NULL,
                                   title             text NOT NULL,
                                   details           text,
                                   status            text NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING', 'ANSWERED')),
                                   answer_text       text,
                                   answered_by       uuid REFERENCES users(id) ON DELETE SET NULL,
                                   answered_at       timestamptz,
                                   notify_customer   boolean NOT NULL DEFAULT true,
                                   asked_at          timestamptz NOT NULL DEFAULT now(),
                                   CONSTRAINT questions_answer_consistency
                                       CHECK (status = 'PENDING' OR answer_text IS NOT NULL)
);
CREATE INDEX idx_project_questions_project_time ON project_questions (project_id, asked_at DESC);
-- unanswered-question queue for supervisors / SLA alerts
CREATE INDEX idx_project_questions_pending ON project_questions (project_id, asked_at)
    WHERE status = 'PENDING';

CREATE TABLE project_question_comments (
                                           id                 uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                                           question_id        uuid NOT NULL REFERENCES project_questions(id) ON DELETE CASCADE,
                                           author_id          uuid REFERENCES users(id) ON DELETE SET NULL,
                                           author_role        user_role,
                                           content            text NOT NULL,
                                           is_official_answer boolean NOT NULL DEFAULT false,
                                           created_at         timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_question_comments_question ON project_question_comments (question_id, created_at);

-- Likes on a question OR a comment (replaces the liked_by arrays).
CREATE TABLE project_question_likes (
                                        user_id      uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                                        question_id  uuid REFERENCES project_questions(id) ON DELETE CASCADE,
                                        comment_id   uuid REFERENCES project_question_comments(id) ON DELETE CASCADE,
                                        created_at   timestamptz NOT NULL DEFAULT now(),
                                        CONSTRAINT likes_exactly_one_target CHECK (num_nonnulls(question_id, comment_id) = 1)
);
CREATE UNIQUE INDEX uq_question_likes_question ON project_question_likes (question_id, user_id)
    WHERE question_id IS NOT NULL;
CREATE UNIQUE INDEX uq_question_likes_comment ON project_question_likes (comment_id, user_id)
    WHERE comment_id IS NOT NULL;

-- Defects: customer reports (warranty page), company assigns, supervisor fixes.
-- One table replaces companyDefects.json and tenant_warranty.json "defects".
CREATE TABLE defects (
                         id                      uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                         project_id              uuid NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
                         code                    text NOT NULL,                 -- 'DEF-001'
                         title                   text NOT NULL,
                         area                    text,
                         description             text,
                         priority                text NOT NULL DEFAULT 'Medium' CHECK (priority IN ('Low', 'Medium', 'High')),
                         status                  text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'in-progress', 'resolved')),
                         reported_by             uuid REFERENCES users(id) ON DELETE SET NULL,
                         assigned_supervisor_id  uuid REFERENCES users(id) ON DELETE SET NULL,
                         reported_at             timestamptz NOT NULL DEFAULT now(),
                         resolved_at             timestamptz,
                         updated_at              timestamptz NOT NULL DEFAULT now(),
                         UNIQUE (project_id, code)
);
CREATE INDEX idx_defects_project_status ON defects (project_id, status);
CREATE INDEX idx_defects_supervisor_open ON defects (assigned_supervisor_id) WHERE status <> 'resolved';
-- "unassigned warranty defect" alerts
CREATE INDEX idx_defects_unassigned ON defects (reported_at)
    WHERE assigned_supervisor_id IS NULL AND status <> 'resolved';
SELECT attach_updated_at_trigger('defects');

-- -----------------------------------------------------------------------------
-- Notifications (all roles)
-- -----------------------------------------------------------------------------
CREATE TABLE notifications (
                               id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                               user_id             uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                               project_id          uuid REFERENCES projects(id) ON DELETE CASCADE,
                               title               text NOT NULL,
                               description         text,
                               category            text,
                               priority            text CHECK (priority IN ('low', 'medium', 'high')),
                               is_read             boolean NOT NULL DEFAULT false,
                               read_at             timestamptz,
                               resolved            boolean,
                               reply_text          text,
                               source_entity_type  text,       -- 'meeting', 'delay', 'question', ...
                               source_entity_id    text,
                               created_at          timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_notifications_user_time ON notifications (user_id, created_at DESC);
CREATE INDEX idx_notifications_user_unread ON notifications (user_id) WHERE NOT is_read;
CREATE INDEX idx_notifications_source ON notifications (source_entity_type, source_entity_id);

-- -----------------------------------------------------------------------------
-- Shared business functions
-- -----------------------------------------------------------------------------

-- Access check used by every role's queries / API routes:
--   admin                  -> everything
--   company / management   -> every project of their company
--   supervisor / customer  -> only assigned projects (or the client of record)
CREATE FUNCTION user_can_access_project(p_user_id uuid, p_project_id uuid)
    RETURNS boolean
    LANGUAGE sql STABLE AS $$
SELECT EXISTS (
    SELECT 1
    FROM users u
             JOIN projects p ON p.id = p_project_id
    WHERE u.id = p_user_id
      AND u.status = 'Active'
      AND (
        u.role = 'admin'
            OR (u.role IN ('company', 'company-management') AND u.company_id = p.company_id)
            OR p.client_user_id = u.id
            OR EXISTS (SELECT 1 FROM project_assignments a
                       WHERE a.project_id = p.id AND a.user_id = u.id)
        )
);
$$;

-- Resolve a live session to its user (mirrors lib/auth/auth.ts getCurrentUser).
CREATE FUNCTION get_session_user(p_session_id uuid)
    RETURNS SETOF users
LANGUAGE sql STABLE AS $$
SELECT u.*
FROM sessions s
         JOIN users u ON u.id = s.user_id
WHERE s.id = p_session_id
  AND s.revoked_at IS NULL
  AND s.expires_at > now()
  AND u.status = 'Active';
$$;

-- Housekeeping: delete expired / revoked sessions. Returns rows removed.
CREATE FUNCTION purge_expired_sessions() RETURNS integer
    LANGUAGE plpgsql AS $$
DECLARE removed integer;
BEGIN
DELETE FROM sessions WHERE expires_at < now() OR revoked_at IS NOT NULL;
GET DIAGNOSTICS removed = ROW_COUNT;
RETURN removed;
END;
$$;

-- One call for any role to send a notification.
CREATE FUNCTION notify_user(
    p_user_id uuid,
    p_title text,
    p_description text DEFAULT NULL,
    p_category text DEFAULT NULL,
    p_project_id uuid DEFAULT NULL,
    p_source_type text DEFAULT NULL,
    p_source_id text DEFAULT NULL
) RETURNS uuid
    LANGUAGE sql AS $$
    INSERT INTO notifications (user_id, title, description, category, project_id,
                               source_entity_type, source_entity_id)
    VALUES (p_user_id, p_title, p_description, p_category, p_project_id,
            p_source_type, p_source_id)
    RETURNING id;
$$;

-- Progress roll-up: checklist -> stage -> project.
-- Stage progress = % of checklist items completed.
-- Project progress = stage progress weighted by stage weight (default 1).
-- Project current_stage = first Active stage, else first Pending, else last.
CREATE FUNCTION recalc_project_progress(p_project_id uuid) RETURNS void
    LANGUAGE sql AS $$
UPDATE projects p
SET progress = COALESCE((
                            SELECT round(sum(s.progress * COALESCE(s.weight, 1))
                                             / NULLIF(sum(COALESCE(s.weight, 1)), 0), 2)
                            FROM project_stages s WHERE s.project_id = p.id), 0),
    current_stage = (
        SELECT s.name FROM project_stages s
        WHERE s.project_id = p.id
        ORDER BY CASE s.status WHEN 'Active' THEN 0 WHEN 'Pending' THEN 1 ELSE 2 END,
                 CASE WHEN s.status = 'Completed' THEN -s.position ELSE s.position END
    LIMIT 1)
WHERE p.id = p_project_id;
$$;

CREATE FUNCTION trg_checklist_completion_stamp() RETURNS trigger
    LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.completed AND NOT OLD.completed THEN
        NEW.completed_at := COALESCE(NEW.completed_at, now());
    ELSIF NOT NEW.completed THEN
        NEW.completed_at := NULL;
        NEW.completed_by := NULL;
END IF;
RETURN NEW;
END;
$$;

CREATE FUNCTION trg_checklist_after_change() RETURNS trigger
    LANGUAGE plpgsql AS $$
DECLARE v_stage uuid := COALESCE(NEW.stage_id, OLD.stage_id);
BEGIN
UPDATE project_stages s
SET progress = COALESCE((
                            SELECT round(100.0 * count(*) FILTER (WHERE c.completed) / NULLIF(count(*), 0), 2)
                            FROM project_stage_checklist_items c WHERE c.stage_id = s.id), s.progress)
WHERE s.id = v_stage;
RETURN NULL;
END;
$$;

CREATE FUNCTION trg_stage_after_change() RETURNS trigger
    LANGUAGE plpgsql AS $$
BEGIN
    PERFORM recalc_project_progress(COALESCE(NEW.project_id, OLD.project_id));
RETURN NULL;
END;
$$;

CREATE TRIGGER trg_checklist_stamp_completion
    BEFORE UPDATE ON project_stage_checklist_items
    FOR EACH ROW EXECUTE FUNCTION trg_checklist_completion_stamp();

CREATE TRIGGER trg_checklist_rollup
    AFTER INSERT OR UPDATE OF completed OR DELETE ON project_stage_checklist_items
    FOR EACH ROW EXECUTE FUNCTION trg_checklist_after_change();

CREATE TRIGGER trg_stage_rollup
    AFTER INSERT OR UPDATE OF progress, status, weight OR DELETE ON project_stages
    FOR EACH ROW EXECUTE FUNCTION trg_stage_after_change();

COMMIT;
