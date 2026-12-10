-- =============================================================================
-- 0003_company_management.sql
-- Role: company-management (executive / governance portal - /company-management/*)
-- Depends on: 0001_common.sql only.
--
--   Replaces JSON files:
--     data/company/governanceSettings.json
--     data/company-management/audit.json
--     data/company-management/reports.json
-- =============================================================================

BEGIN;

-- -----------------------------------------------------------------------------
-- Governance settings (licence, alert thresholds, security, escalation)
-- -----------------------------------------------------------------------------
CREATE TABLE governance_settings (
                                     company_id                         uuid PRIMARY KEY REFERENCES companies(id) ON DELETE CASCADE,
                                     license_tier                       text,
                                     active_sites_limit                 integer CHECK (active_sites_limit >= 0),
                                     billing_period                     text,
    -- alert thresholds
                                     project_delay_alert_days           integer NOT NULL DEFAULT 5  CHECK (project_delay_alert_days >= 0),
                                     unanswered_question_sla_hours      integer NOT NULL DEFAULT 24 CHECK (unanswered_question_sla_hours >= 0),
                                     unassigned_warranty_defect_days    integer NOT NULL DEFAULT 3  CHECK (unassigned_warranty_defect_days >= 0),
                                     daily_digest_email_enabled         boolean NOT NULL DEFAULT true,
    -- security policies
                                     enforce_2fa                        boolean NOT NULL DEFAULT false,
                                     session_timeout_minutes            integer NOT NULL DEFAULT 60  CHECK (session_timeout_minutes > 0),
                                     audit_log_retention_days           integer NOT NULL DEFAULT 365 CHECK (audit_log_retention_days > 0),
                                     sso_provider                       text,
    -- escalation rules
                                     auto_escalate_delay_to_management  boolean NOT NULL DEFAULT true,
                                     escalate_high_severity_defect      boolean NOT NULL DEFAULT true,
                                     notify_supervisor_on_new_question  boolean NOT NULL DEFAULT true,
                                     updated_at                         timestamptz NOT NULL DEFAULT now()
);
SELECT attach_updated_at_trigger('governance_settings');

-- -----------------------------------------------------------------------------
-- Audit log
-- -----------------------------------------------------------------------------
CREATE TABLE audit_logs (
                            id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
                            company_id   uuid NOT NULL REFERENCES companies(id) ON DELETE CASCADE,
                            code         text,                       -- 'LOG-9032' (display id)
                            occurred_at  timestamptz NOT NULL DEFAULT now(),
                            actor_id     uuid REFERENCES users(id) ON DELETE SET NULL,
    -- denormalised on purpose: the log must survive user renames / deletion
                            actor_name   text NOT NULL,
                            actor_role   text,
                            action       text NOT NULL,
                            module       text NOT NULL,              -- 'Projects', 'Documents', 'Billing', ...
                            details      text,
                            ip_address   inet,
                            ip_location  text,                       -- '(Sydney, AU)'
                            severity     text NOT NULL DEFAULT 'Info' CHECK (severity IN ('Info', 'Warning', 'Critical'))
);
CREATE INDEX idx_audit_logs_company_time ON audit_logs (company_id, occurred_at DESC);
CREATE INDEX idx_audit_logs_company_module ON audit_logs (company_id, module, occurred_at DESC);
CREATE INDEX idx_audit_logs_actor ON audit_logs (actor_id, occurred_at DESC);
-- fast "open flags" lookups
CREATE INDEX idx_audit_logs_flagged ON audit_logs (company_id, occurred_at DESC)
    WHERE severity <> 'Info';

-- Write an audit entry; actor name / role are snapshotted from the user.
CREATE FUNCTION log_audit_event(
    p_company_id uuid,
    p_actor_id   uuid,
    p_action     text,
    p_module     text,
    p_details    text DEFAULT NULL,
    p_severity   text DEFAULT 'Info',
    p_ip_address inet DEFAULT NULL
) RETURNS bigint
    LANGUAGE sql AS $$
    INSERT INTO audit_logs (company_id, actor_id, actor_name, actor_role,
                            action, module, details, severity, ip_address)
SELECT p_company_id, p_actor_id,
       COALESCE(pr.full_name, u.username, 'System'),
       u.role::text,
    p_action, p_module, p_details, p_severity, p_ip_address
FROM (SELECT 1) AS one
         LEFT JOIN users u          ON u.id = p_actor_id
         LEFT JOIN user_profiles pr ON pr.user_id = u.id
    RETURNING id;
$$;

-- Delete logs older than each company's retention policy. Returns rows removed.
CREATE FUNCTION purge_expired_audit_logs() RETURNS integer
    LANGUAGE plpgsql AS $$
DECLARE removed integer;
BEGIN
DELETE FROM audit_logs l
    USING companies c
    LEFT JOIN governance_settings g ON g.company_id = c.id
WHERE l.company_id = c.id
  AND l.occurred_at < now() - make_interval(days => COALESCE(g.audit_log_retention_days, 365));
GET DIAGNOSTICS removed = ROW_COUNT;
RETURN removed;
END;
$$;

-- -----------------------------------------------------------------------------
-- Compliance readiness
-- -----------------------------------------------------------------------------
CREATE TABLE compliance_categories (
                                       id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                                       company_id  uuid NOT NULL REFERENCES companies(id) ON DELETE CASCADE,
                                       code        text NOT NULL,                -- 'cat-workload'
                                       name        text NOT NULL,
                                       score       numeric(5,2) NOT NULL CHECK (score BETWEEN 0 AND 100),
                                       color       text,
                                       updated_at  timestamptz NOT NULL DEFAULT now(),
                                       UNIQUE (company_id, code)
);
SELECT attach_updated_at_trigger('compliance_categories');

CREATE TABLE regulatory_frameworks (
                                       id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                                       company_id  uuid NOT NULL REFERENCES companies(id) ON DELETE CASCADE,
                                       code        text NOT NULL,                -- 'fw-sopa'
                                       name        text NOT NULL,
                                       standard    text,
                                       status      text NOT NULL DEFAULT 'Pending Review'
                                           CHECK (status IN ('Certified', 'Compliant', 'Verified', 'Pending Review')),
                                       score       numeric(5,2) CHECK (score BETWEEN 0 AND 100),
                                       last_audit  date,
                                       updated_at  timestamptz NOT NULL DEFAULT now(),
                                       UNIQUE (company_id, code)
);
CREATE INDEX idx_regulatory_frameworks_status ON regulatory_frameworks (company_id, status);
SELECT attach_updated_at_trigger('regulatory_frameworks');

-- Headline numbers for the audit page (replaces the hard-coded "stats" block).
CREATE VIEW company_compliance_summary AS
SELECT
    c.id AS company_id,
    (SELECT round(avg(score), 1) FROM compliance_categories cc WHERE cc.company_id = c.id)
         AS compliance_score,
    (SELECT count(*) FROM audit_logs l
     WHERE l.company_id = c.id AND l.severity <> 'Info'
       AND l.occurred_at > now() - interval '30 days')
        AS open_flags,
        (SELECT count(*) FROM audit_logs l
        WHERE l.company_id = c.id
        AND l.occurred_at >= date_trunc('year', now()))
        AS audit_events_ytd,
        (SELECT count(*) FROM regulatory_frameworks f
        WHERE f.company_id = c.id AND f.status = 'Pending Review')
        AS frameworks_pending
        FROM companies c;

-- -----------------------------------------------------------------------------
-- Reports & analytics
-- -----------------------------------------------------------------------------

-- Pre-computed report payloads per timeframe ('Q2 2026', 'Last 30 Days', ...).
-- The page shape (stats, monthlyTrends, stageDurations, bottleneck,
-- regionalReports) is kept as JSONB so it can be regenerated by a job
-- without schema churn.
CREATE TABLE report_snapshots (
                                  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                                  company_id        uuid NOT NULL REFERENCES companies(id) ON DELETE CASCADE,
                                  timeframe         text NOT NULL,
                                  payload           jsonb NOT NULL,
                                  synchronized_at   timestamptz NOT NULL DEFAULT now(),
                                  UNIQUE (company_id, timeframe)
);

-- Live numbers straight from project data (use instead of / to build snapshots).
CREATE VIEW company_project_stats AS
SELECT
    p.company_id,
    count(*)                                              AS total_projects,
    count(*) FILTER (WHERE p.status <> 'Completed')       AS active_sites,
    count(*) FILTER (WHERE p.status = 'Completed')        AS completed_sites,
    count(*) FILTER (WHERE p.status = 'On Track')         AS on_track,
    count(*) FILTER (WHERE p.status IN ('Delayed', 'At Risk', 'Action Required')) AS needs_attention,
    round(avg(p.progress), 1)                             AS avg_progress,
    sum(p.contract_value)                                 AS total_contract_value
FROM projects p
GROUP BY p.company_id;

CREATE VIEW company_regional_stats AS
SELECT
    p.company_id,
    COALESCE(p.region, 'Unknown')                         AS region,
    count(DISTINCT p.id)                                              AS total_sites,
    count(DISTINCT p.id) FILTER (WHERE p.status <> 'Completed')       AS active_sites,
    round(100.0 * count(DISTINCT p.id) FILTER (WHERE p.status IN ('On Track', 'Completed'))
          / NULLIF(count(DISTINCT p.id), 0), 1)                       AS on_time_pct,
    count(DISTINCT a.user_id)                                         AS supervisors
FROM projects p
         LEFT JOIN project_assignments a ON a.project_id = p.id AND a.role = 'supervisor'
GROUP BY p.company_id, COALESCE(p.region, 'Unknown');

COMMIT;
