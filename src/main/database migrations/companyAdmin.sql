-- =============================================================================
-- 0002_company.sql
-- Role: company (builder admin portal - /company/*)
-- Depends on: 0001_common.sql only.
--
--   Replaces JSON files:
--     data/company/companyProfile.json, companySettings.json,
--     localisation.json, faq.json, aiFaqTrends.json, companyDocuments.json,
--     stageTemplates.json, organizationUsers.json (now a view)
--   companyProjects.json / companyDefects.json are served by the common
--   projects / defects tables (see views at the bottom).
-- =============================================================================

BEGIN;

-- -----------------------------------------------------------------------------
-- Company profile & branding
-- -----------------------------------------------------------------------------
CREATE TABLE company_profiles (
                                  company_id        uuid PRIMARY KEY REFERENCES companies(id) ON DELETE CASCADE,
                                  business_address  text,
                                  contact_number    text,
                                  primary_email     citext,
                                  website_url       text,
                                  timezone          text NOT NULL DEFAULT 'Australia/Melbourne',
                                  default_currency  text NOT NULL DEFAULT 'AUD ($)',
                                  logo_url          text,
                                  updated_at        timestamptz NOT NULL DEFAULT now()
);
SELECT attach_updated_at_trigger('company_profiles');

CREATE TABLE company_branding (
                                  company_id       uuid PRIMARY KEY REFERENCES companies(id) ON DELETE CASCADE,
                                  logo_url         text,
                                  logo_name        text,
                                  primary_color    text NOT NULL DEFAULT '#ffb162' CHECK (primary_color   ~ '^#[0-9a-fA-F]{6}$'),
    secondary_color  text NOT NULL DEFAULT '#2c3b4d' CHECK (secondary_color ~ '^#[0-9a-fA-F]{6}$'),
    accent_color     text NOT NULL DEFAULT '#a35139' CHECK (accent_color    ~ '^#[0-9a-fA-F]{6}$'),
    locale           text NOT NULL DEFAULT 'en-AU',
    timezone         text NOT NULL DEFAULT 'Australia/Melbourne',
    updated_at       timestamptz NOT NULL DEFAULT now()
);
SELECT attach_updated_at_trigger('company_branding');

-- -----------------------------------------------------------------------------
-- Localisation & translations
-- -----------------------------------------------------------------------------
CREATE TABLE company_localisation (
                                      company_id            uuid PRIMARY KEY REFERENCES companies(id) ON DELETE CASCADE,
                                      default_locale        text NOT NULL DEFAULT 'en-AU',
                                      default_locale_label  text,
                                      region_standard       text,
                                      primary_timezone      text NOT NULL DEFAULT 'Australia/Melbourne',
                                      timezone_label        text,
                                      currency_standard     text,
                                      date_standard         text,
                                      time_standard         text,
                                      updated_at            timestamptz NOT NULL DEFAULT now()
);
SELECT attach_updated_at_trigger('company_localisation');

CREATE TABLE company_supported_languages (
                                             company_id  uuid NOT NULL REFERENCES companies(id) ON DELETE CASCADE,
                                             code        text NOT NULL,            -- 'es-ES'
                                             name        text NOT NULL,            -- 'Spanish'
                                             PRIMARY KEY (company_id, code)
);

CREATE TABLE translation_keys (
                                  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                                  company_id    uuid NOT NULL REFERENCES companies(id) ON DELETE CASCADE,
                                  code          text,                   -- 'TR-006'
                                  key           text NOT NULL,          -- 'stage.lockup_delayed_weather'
                                  category      text,
                                  status        text NOT NULL DEFAULT 'Missing'
                                      CHECK (status IN ('Translated', 'Pending Review', 'Missing')),
                                  updated_at    timestamptz NOT NULL DEFAULT now(),
                                  UNIQUE (company_id, key)
);
CREATE INDEX idx_translation_keys_company_status ON translation_keys (company_id, status);
SELECT attach_updated_at_trigger('translation_keys');

-- One row per locale (replaces the enAU / zhCN / viVN / esES columns so new
-- languages need no schema change).
CREATE TABLE translation_values (
                                    translation_key_id  uuid NOT NULL REFERENCES translation_keys(id) ON DELETE CASCADE,
                                    locale              text NOT NULL,     -- 'en-AU', 'zh-CN', ...
                                    value               text NOT NULL,
                                    PRIMARY KEY (translation_key_id, locale)
);

-- -----------------------------------------------------------------------------
-- FAQ / AI assistant knowledge
-- -----------------------------------------------------------------------------
CREATE TABLE faq_entries (
                             id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                             company_id  uuid NOT NULL REFERENCES companies(id) ON DELETE CASCADE,
                             category    text NOT NULL,
                             question    text NOT NULL,
                             answer      text NOT NULL,
                             position    integer NOT NULL DEFAULT 0,
                             updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_faq_entries_company_category ON faq_entries (company_id, category, position);
SELECT attach_updated_at_trigger('faq_entries');

CREATE TABLE faq_guardrails (
                                id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                                company_id  uuid NOT NULL REFERENCES companies(id) ON DELETE CASCADE,
                                rule        text NOT NULL,
                                position    integer NOT NULL DEFAULT 0
);
CREATE INDEX idx_faq_guardrails_company ON faq_guardrails (company_id, position);

CREATE TABLE faq_knowledge_documents (
                                         id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                                         company_id      uuid NOT NULL REFERENCES companies(id) ON DELETE CASCADE,
                                         name            text NOT NULL,
                                         storage_path    text,
                                         file_size_bytes bigint CHECK (file_size_bytes >= 0),
                                         uploaded_by     uuid REFERENCES users(id) ON DELETE SET NULL,
                                         uploaded_at     timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_faq_knowledge_documents_company ON faq_knowledge_documents (company_id);

CREATE TABLE ai_faq_trends (
                               id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                               company_id          uuid NOT NULL REFERENCES companies(id) ON DELETE CASCADE,
                               code                text,                         -- 'FAQ-01'
                               category            text NOT NULL,
                               question            text NOT NULL,
                               query_count         integer NOT NULL DEFAULT 0 CHECK (query_count >= 0),
                               ai_resolution_rate  numeric(5,2) CHECK (ai_resolution_rate BETWEEN 0 AND 100),
                               escalation_count    integer NOT NULL DEFAULT 0 CHECK (escalation_count >= 0),
                               status              text NOT NULL DEFAULT 'Needs Review'
                                   CHECK (status IN ('Optimized', 'Needs Review', 'Low Accuracy')),
                               sample_answer       text,
                               last_trained        date,
                               UNIQUE (company_id, code)
);
CREATE INDEX idx_ai_faq_trends_company_queries ON ai_faq_trends (company_id, query_count DESC);

-- -----------------------------------------------------------------------------
-- Company-wide documents (safety manuals, compliance guides)
-- -----------------------------------------------------------------------------
CREATE TABLE company_documents (
                                   id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                                   company_id      uuid NOT NULL REFERENCES companies(id) ON DELETE CASCADE,
                                   name            text NOT NULL,
                                   category        text NOT NULL,
    -- NULL = visible to all roles ("All Roles" in the JSON)
                                   visible_to      user_role[],
                                   description     text,
                                   file_name       text NOT NULL,
                                   file_type       text,
                                   file_size_bytes bigint CHECK (file_size_bytes >= 0),
                                   storage_path    text,
                                   uploaded_by     uuid REFERENCES users(id) ON DELETE SET NULL,
                                   uploaded_at     timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_company_documents_company_category ON company_documents (company_id, category);
CREATE INDEX idx_company_documents_visible_to ON company_documents USING gin (visible_to);

-- -----------------------------------------------------------------------------
-- Stage templates (blueprint copied into project_stages for new projects)
-- -----------------------------------------------------------------------------
CREATE TABLE stage_templates (
                                 id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                                 company_id  uuid NOT NULL REFERENCES companies(id) ON DELETE CASCADE,
                                 name        text NOT NULL DEFAULT 'Default',
                                 is_default  boolean NOT NULL DEFAULT true,
                                 created_at  timestamptz NOT NULL DEFAULT now(),
                                 updated_at  timestamptz NOT NULL DEFAULT now(),
                                 UNIQUE (company_id, name)
);
-- only one default template per company
CREATE UNIQUE INDEX uq_stage_templates_default ON stage_templates (company_id) WHERE is_default;
SELECT attach_updated_at_trigger('stage_templates');

CREATE TABLE stage_template_stages (
                                       id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                                       template_id  uuid NOT NULL REFERENCES stage_templates(id) ON DELETE CASCADE,
                                       name         text NOT NULL,
                                       description  text,
                                       weight       numeric(5,2) NOT NULL DEFAULT 0 CHECK (weight >= 0),
                                       position     smallint NOT NULL,
                                       UNIQUE (template_id, position)
);

CREATE TABLE stage_template_checklist_items (
                                                id                 uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                                                template_stage_id  uuid NOT NULL REFERENCES stage_template_stages(id) ON DELETE CASCADE,
                                                label              text NOT NULL,
                                                position           smallint NOT NULL DEFAULT 0
);
CREATE INDEX idx_template_checklist_stage ON stage_template_checklist_items (template_stage_id, position);

-- Link project stages back to the template they came from.
ALTER TABLE project_stages
    ADD CONSTRAINT fk_project_stages_template_stage
        FOREIGN KEY (template_stage_id) REFERENCES stage_template_stages(id) ON DELETE SET NULL;
CREATE INDEX idx_project_stages_template_stage ON project_stages (template_stage_id);

-- Copy a template's stages + checklists into a project that has no stages yet.
-- Returns the number of stages created.
CREATE FUNCTION apply_stage_template(p_project_id uuid, p_template_id uuid DEFAULT NULL)
    RETURNS integer
    LANGUAGE plpgsql AS $$
DECLARE
v_company   uuid;
    v_template  uuid := p_template_id;
    v_tstage    record;
    v_new_stage uuid;
    v_count     integer := 0;
BEGIN
SELECT company_id INTO v_company FROM projects WHERE id = p_project_id;
IF v_company IS NULL THEN
        RAISE EXCEPTION 'project % not found', p_project_id;
END IF;

    IF v_template IS NULL THEN
SELECT id INTO v_template FROM stage_templates
WHERE company_id = v_company AND is_default;
ELSIF NOT EXISTS (SELECT 1 FROM stage_templates
                      WHERE id = v_template AND company_id = v_company) THEN
        RAISE EXCEPTION 'template % does not belong to the project''s company', v_template;
END IF;

    IF v_template IS NULL THEN
        RAISE EXCEPTION 'company % has no default stage template', v_company;
END IF;

    IF EXISTS (SELECT 1 FROM project_stages WHERE project_id = p_project_id) THEN
        RAISE EXCEPTION 'project % already has stages', p_project_id;
END IF;

FOR v_tstage IN
SELECT * FROM stage_template_stages WHERE template_id = v_template ORDER BY position
    LOOP
INSERT INTO project_stages (project_id, template_stage_id, name, description, position, weight)
VALUES (p_project_id, v_tstage.id, v_tstage.name, v_tstage.description,
    v_tstage.position, v_tstage.weight)
    RETURNING id INTO v_new_stage;

INSERT INTO project_stage_checklist_items (stage_id, label, position)
SELECT v_new_stage, label, position
FROM stage_template_checklist_items
WHERE template_stage_id = v_tstage.id;

v_count := v_count + 1;
END LOOP;

RETURN v_count;
END;
$$;

-- -----------------------------------------------------------------------------
-- Views for the company portal
-- -----------------------------------------------------------------------------

-- Replaces organizationUsers.json.
CREATE VIEW organization_users AS
SELECT
    u.id,
    u.company_id,
    COALESCE(pr.full_name, u.username)   AS name,
    u.email,
    pr.phone,
    u.role,
    u.status,
    pr.avatar_bg,
    u.last_active_at,
    COALESCE(array_agg(p.code ORDER BY p.code) FILTER (WHERE p.id IS NOT NULL), '{}') AS assigned_projects,
    count(p.id)                          AS assigned_projects_count
FROM users u
         LEFT JOIN user_profiles pr      ON pr.user_id = u.id
         LEFT JOIN project_assignments a ON a.user_id = u.id
         LEFT JOIN projects p            ON p.id = a.project_id
GROUP BY u.id, pr.user_id;

-- Replaces companyDefects.json (defect + project + supervisor names).
CREATE VIEW company_defects_overview AS
SELECT
    d.id,
    d.code,
    p.company_id,
    p.id                                         AS project_id,
    p.code                                       AS project_code,
    p.client_name,
    d.title,
    d.area,
    d.priority,
    d.status,
    d.description,
    d.reported_at,
    COALESCE(sp.full_name, su.username, 'Unassigned') AS assigned_supervisor
FROM defects d
         JOIN projects p           ON p.id = d.project_id
         LEFT JOIN users su        ON su.id = d.assigned_supervisor_id
         LEFT JOIN user_profiles sp ON sp.user_id = su.id;

COMMIT;
