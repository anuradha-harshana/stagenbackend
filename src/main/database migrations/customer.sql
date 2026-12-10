-- =============================================================================
-- 0005_customer.sql
-- Role: customer (home-owner portal - /customer/*)
-- Depends on: 0001_common.sql only.
--
--   Replaces JSON files:
--     data/customer/customerSettings.json (customer-only parts; the shared
--       parts are in user_settings, the profile is in user_profiles)
--     data/tenants/tenant_invoices.json
--     data/tenants/tenant_warranty.json (warranties + maintenance;
--       defects live in the common "defects" table)
-- =============================================================================

BEGIN;

-- -----------------------------------------------------------------------------
-- Customer-only preferences (privacy, billing, AI notifications)
-- -----------------------------------------------------------------------------
CREATE TABLE customer_preferences (
                                      user_id               uuid PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
                                      ai_notifications      boolean NOT NULL DEFAULT true,
                                      profile_visibility    text NOT NULL DEFAULT 'Only Construction Team',
                                      data_sharing          boolean NOT NULL DEFAULT false,
                                      billing_plan          text,
                                      billing_email         citext,
                                      payment_method        text,
                                      billing_cycle         text NOT NULL DEFAULT 'Monthly',
                                      updated_at            timestamptz NOT NULL DEFAULT now()
);
SELECT attach_updated_at_trigger('customer_preferences');

-- -----------------------------------------------------------------------------
-- Invoices & payment milestones
-- -----------------------------------------------------------------------------
CREATE TABLE invoices (
                          id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                          project_id   uuid NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
                          number       text NOT NULL,                       -- 'INV-001'
                          description  text NOT NULL,
                          issued_on    date NOT NULL,
                          due_on       date NOT NULL,
                          amount       numeric(14,2) NOT NULL CHECK (amount >= 0),
                          status       text NOT NULL DEFAULT 'Upcoming'
                              CHECK (status IN ('Upcoming', 'Pending', 'Paid', 'Overdue', 'Failed')),
                          paid_at      timestamptz,
                          created_at   timestamptz NOT NULL DEFAULT now(),
                          updated_at   timestamptz NOT NULL DEFAULT now(),
                          UNIQUE (project_id, number),
                          CONSTRAINT invoices_due_after_issue CHECK (due_on >= issued_on),
                          CONSTRAINT invoices_paid_has_date   CHECK (status <> 'Paid' OR paid_at IS NOT NULL)
);
CREATE INDEX idx_invoices_project_due ON invoices (project_id, due_on);
-- next-due / overdue lookups
CREATE INDEX idx_invoices_unpaid_due ON invoices (due_on) WHERE status <> 'Paid';
SELECT attach_updated_at_trigger('invoices');

CREATE TABLE payment_milestones (
                                    id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                                    project_id       uuid NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
                                    invoice_id       uuid REFERENCES invoices(id) ON DELETE SET NULL,
                                    label            text NOT NULL,
                                    amount           numeric(14,2) NOT NULL CHECK (amount >= 0),
                                    due_on           date,
                                    status           text NOT NULL DEFAULT 'upcoming' CHECK (status IN ('paid', 'upcoming', 'overdue')),
                                    pct_of_contract  numeric(5,2) CHECK (pct_of_contract BETWEEN 0 AND 100),
                                    position         smallint NOT NULL DEFAULT 0
);
CREATE INDEX idx_payment_milestones_project ON payment_milestones (project_id, position);

-- -----------------------------------------------------------------------------
-- Warranties & maintenance schedule
-- -----------------------------------------------------------------------------
CREATE TABLE warranties (
                            id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                            project_id   uuid NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
                            title        text NOT NULL,                       -- 'HVAC & Ventilation'
                            provider     text,
                            icon_key     text,
                            description  text,
                            starts_on    date NOT NULL,
                            expires_on   date NOT NULL,
                            status       text NOT NULL DEFAULT 'Active' CHECK (status IN ('Active', 'Expired', 'Void')),
                            CONSTRAINT warranties_valid_range CHECK (expires_on > starts_on)
);
CREATE INDEX idx_warranties_project ON warranties (project_id);
CREATE INDEX idx_warranties_active_expiry ON warranties (expires_on) WHERE status = 'Active';

CREATE TABLE maintenance_schedule (
                                      id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
                                      project_id    uuid NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
                                      title         text NOT NULL,
                                      provider      text,
                                      scheduled_on  date NOT NULL,
                                      status        text NOT NULL DEFAULT 'upcoming' CHECK (status IN ('completed', 'scheduled', 'upcoming')),
                                      notes         text
);
CREATE INDEX idx_maintenance_schedule_project_date ON maintenance_schedule (project_id, scheduled_on);

-- -----------------------------------------------------------------------------
-- Functions & views
-- -----------------------------------------------------------------------------

-- Flip unpaid invoices past their due date to 'Overdue'. Run daily.
CREATE FUNCTION mark_overdue_invoices() RETURNS integer
    LANGUAGE plpgsql AS $$
DECLARE changed integer;
BEGIN
UPDATE invoices SET status = 'Overdue'
WHERE status IN ('Upcoming', 'Pending') AND due_on < current_date;
GET DIAGNOSTICS changed = ROW_COUNT;

UPDATE payment_milestones SET status = 'overdue'
WHERE status = 'upcoming' AND due_on < current_date;

RETURN changed;
END;
$$;

-- Flip warranties past their expiry date to 'Expired'. Run daily.
CREATE FUNCTION expire_warranties() RETURNS integer
    LANGUAGE plpgsql AS $$
DECLARE changed integer;
BEGIN
UPDATE warranties SET status = 'Expired'
WHERE status = 'Active' AND expires_on < current_date;
GET DIAGNOSTICS changed = ROW_COUNT;
RETURN changed;
END;
$$;

-- Replaces the contract_value / amount_paid / outstanding / next_due fields
-- that were duplicated across tenants.json and tenant_invoices.json.
CREATE VIEW customer_project_financials AS
SELECT
    p.id                                              AS project_id,
    p.contract_value,
    COALESCE(paid.total, 0)                           AS amount_paid,
    p.contract_value - COALESCE(paid.total, 0)        AS outstanding,
    nxt.amount                                        AS next_due_amount,
    nxt.description                                   AS next_due_label,
    nxt.due_on                                        AS next_due_date
FROM projects p
         LEFT JOIN LATERAL (
    SELECT sum(amount) AS total FROM invoices
    WHERE project_id = p.id AND status = 'Paid'
        ) paid ON true
         LEFT JOIN LATERAL (
    SELECT amount, description, due_on FROM invoices
    WHERE project_id = p.id AND status <> 'Paid'
    ORDER BY due_on
        LIMIT 1
) nxt ON true;

-- Warranty cards with the computed "period" / "years left".
CREATE VIEW customer_warranty_status AS
SELECT
    w.*,
    round((w.expires_on - w.starts_on) / 365.25, 1)                         AS years_total,
    GREATEST(round((w.expires_on - current_date) / 365.25, 1), 0)           AS years_left
FROM warranties w;

COMMIT;
