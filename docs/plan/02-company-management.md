# Company Management role: 6-week backend plan

Role value: `company-management`. Portal: `/company-management/*`. Read [README.md](README.md) first.

**You also own** the V7 database changes, the seed data and the audit log. Week 1 unblocks everyone, so merge V7 by the end of day 2.

## Screens and endpoints

| Screen | Endpoint in Spring | Today | Week |
|---|---|---|---|
| (all) | V7 migration, dev seed, test database | - | 1 |
| Audit & Compliance | `GET POST PUT /api/company-management/audit` | Route + server page | 2 |
| Dashboard | `GET /api/company-management/dashboard` | Server page | 3 |
| At-Risk Projects | `GET /api/company-management/at-risk`, `POST /projects/{id}/mitigations` | Server page; saving is fake | 3 |
| Settings (governance) | `GET PUT /api/company-management/settings` | Route | 4 |
| Reports & Analytics | `GET POST /api/company-management/reports` | Route + server page | 4 |
| AI/FAQ Trends | `GET PUT /api/company-management/ai-trends` | Route | 4 |
| Customer Insights | `POST /api/company-management/questions/{id}/reply` | Server action | 5 |
| Supervisor Workload | `PUT /api/company-management/projects/{id}/supervisor` | Server action | 5 |
| Warranty & Defects | `GET POST /api/company-management/defects`, `PUT DELETE /{code}` | Server action | 5 |
| Projects, Users, Billing | Company endpoints | Route + server page | Built by Company, weeks 2, 3, 5 |

Problems in the current code to leave behind:
- Governance settings and AI trends are shared by **all** companies.
- The dashboard's recent activity includes other companies' projects.
- The workload and warranty pages list supervisors from every company.

---

## Week 1: Database changes, seed and test database

**Goal:** a schema that fits the screens, realistic data, and tests that run on real PostgreSQL.

**Done when**
- [ ] V1-V7 apply to an empty database
- [ ] The `dev` profile loads the seed; the default profile does not
- [ ] Any developer can write a PostgreSQL integration test by extending one class
- [ ] The seeded IDs match `users.json`

### Backend prompt

```text
You are working in the Stagen Spring Boot 4.1 / Java 27 backend. Read docs/plan/README.md fully,
especially sections 4 and 6, and all SQL files in src/main/resources/db/migration.

PART 1 - test database (merge first)
- Add Testcontainers PostgreSQL support. Check the current artifact names for Boot 4.1 first.
- Create an abstract IntegrationTest base class: postgres:18-alpine through @ServiceConnection, one
  shared container per test run, all Flyway migrations, and stringtype=unspecified in effect (prove it
  with a test that saves and reloads a User, which uses enum and citext columns).
- Add a test that all migrations apply to an empty database.
- If Docker is not running, tests must fail with a clear message, not be skipped silently.

PART 2 - V7__frontend_alignment.sql
Make every change in the README section 6 table. Do not edit V1-V6. Notes:
- Look up the real names of inline CHECK constraints before replacing them.
- project_total_delay_days and project_timeline_summary must ignore delays with resolved_at set.
  project_timeline_summary must return COALESCE(projected_handover, est_handover + delay days) as
  current_projected_completion. CREATE OR REPLACE VIEW cannot rename or reorder columns.
- project_mitigations: id, project_id, note, severity (Low, Medium, High, Critical), created_by,
  created_at; index on (project_id, created_at desc).
- company_portal_sections: primary key (company_id, section), section limited to profile, billing,
  notifications, data jsonb, updated_at with the existing trigger helper.
- delay_messages.project_id: fill in from project_delays for existing rows.
Set spring.flyway.out-of-order=true with a comment explaining the number ranges.
Test each changed constraint and view.

PART 3 - development seed
- src/main/resources/db/dev-seed/V900__dev_seed.sql, loaded only by application-dev.properties, which
  adds that folder to spring.flyway.locations.
- Convert the JSON in <FRONTEND>/data. Some files hold one object rather than a list. Ignore
  company/companyProjects.json, which is an old copy.
- Keep user UUIDs exactly. companies.id = the owner's user id. Users without a status are Active. Do
  NOT copy passwords or session ids: password_hash stays null.
- projects.code = tenant_id. Look up stages by name within the project. Convert display dates to real
  dates and derive region from the address. Set est_handover from original_est_completion.
- Convert delay type "Trade Availability" to Labor. Renumber defect codes to be unique per company,
  merging the duplicates that appear in both companyDefects.json and tenant_warranty.json. Paid invoices
  need paid_at. Month-only warranty dates mean the last day of the month.
- Match people by the names in the files; if a name matches nobody, leave the reference null and list
  it in your summary.
- Add three sample project_questions, one answered, because the JSON has none.
- Triggers recalculate progress after insert. Report where the result differs from the JSON.
- Test that the seed loads and spot-check counts per table.

Update the README's run instructions for the dev profile. Run ./mvnw test and show the result.
```

### Frontend prompt

None this week. Join the day 5 integration check.

---

## Week 2: Audit log and compliance

**Goal:** one audit service that everyone uses, and a working audit screen.

**Done when**
- [ ] Other developers can log a change with one line
- [ ] Logs cannot be changed or deleted through the API
- [ ] The Company > Audit Logs page works with the same endpoint

### Backend prompt

```text
Read docs/plan/README.md and docs/plan/02-company-management.md (week 2). In <FRONTEND> read
app/api/company-management/audit/route.ts, lib/company-management/audit.ts, lib/types/audit.ts,
components/company-management/audit/*, app/(protected)/company/audit-logs/page.tsx and
data/company-management/audit.json.

PART A - AuditService, used by every module
- record(CurrentUser user, String action, AuditModule module, String details, AuditSeverity severity)
  and an overload defaulting to Info. Modules: Projects, Documents, Warranty, Billing, Users, Settings,
  plus others you find in the frontend.
- Same transaction as the change, so the log and the change succeed or fail together.
- Save actor name and role as text, a LOG-<n> code from the row id, and the IP address. The caller is
  Next.js, so take the client IP from X-Forwarded-For only when the request passed the internal key.
- Never record passwords, keys or full request bodies.

PART B - /api/company-management/audit (company, company-management)
- GET {success:true, data:{companyId, companyName, updatedAt, stats, complianceReadiness, logs}} with
  optional search, module and severity filters ("All" means no filter). Do the filtering in SQL and
  escape % and _ in search text. Add an optional limit, default 200, maximum 1000, newest first.
- stats and complianceReadiness come from company_compliance_summary, compliance_categories and
  regulatory_frameworks. Return "Not assessed" when there is no data, as DEFAULT_AUDIT_DATA does. Do not
  invent a data integrity score: return "Not assessed".
- POST {action, module, details, severity?} returns 201 {success:true, log}. Take the user and role from
  CurrentUser and ignore those in the body.
- PUT {type:"category", categoryId, score} updates a compliance score from 0 to 100, for
  company-management only, and is itself audited. Return {success:true, data}.
- Do not implement editing or deleting logs, or {type:"stats"}: return 405 or 400 with a clear message.

TESTS: rollback removes the log entry, filters, special characters in search, ignored body identity,
cross-company access. Run ./mvnw test and show the result. End with a usage example for the team.
```

### Frontend prompt

```text
In the Next.js repo, only when USE_BACKEND is "true": forward GET, POST and PUT of
app/api/company-management/audit/route.ts, passing X-Forwarded-For. Remove the DELETE handler and the
log-editing part of PUT; first confirm no component calls them. Point getCompanyAuditData in
lib/company-management/audit.ts at the backend. Check /company-management/audit and
/company/audit-logs. Run npm run lint and npm run build.
```

---

## Week 3: Executive dashboard and at-risk projects

**Goal:** correct company-wide numbers, and mitigations that are saved.

**Done when**
- [ ] KPI numbers match a manual count of the seed
- [ ] Recent activity shows only this company
- [ ] A logged mitigation is still there after a reload

### Backend prompt

```text
Read docs/plan/README.md and docs/plan/02-company-management.md (week 3). In <FRONTEND> read
lib/company-management/dashboardData.ts (the exact response shape), the dashboard components,
app/(protected)/company-management/at-risk/page.tsx, AtRiskClient.tsx and MitigationModal.tsx.

PART A - DashboardService and GET /api/company-management/dashboard (company, company-management)
- Return CompanyManagementDashboardData: companyId, kpis, stageBreakdown, statusBreakdown (same colours),
  supervisorsWorkload, atRiskProjects (with rawProject), recentActivities, projects.
- Build projects with ProjectViewService. Take money from customer_project_financials.
- Keep public methods the Company developer can reuse in week 5.
- Differences from the current code, on purpose:
  * recentActivities: this company only, newest 10.
  * Workload matches on supervisor id, not on part of their name.
  * delayDays: the real number of unresolved days. Today it shows 5 when unknown; return 0.
  * Missing supervisor is "Unassigned", not "Assigned Supervisor".
- A company with no projects returns zeros and empty lists, with no division errors.

PART B - at-risk
- GET /api/company-management/at-risk returns {projects:[Project], allProjectsCount}. At risk means
  status Delayed, Action Required or At Risk, or unresolved delay days above zero, and not Completed.
- The frontend's status type has no "At Risk"; check how each screen handles it and tell the team if
  ProjectViewService should map it.
- POST /api/company-management/projects/{id}/mitigations {note, severity} returns 201 {mitigation,
  project}. Note required, up to 2000 characters. In one transaction save it, update
  projects.risk_severity, add a project activity with neutral wording (customers can see activities, so
  do not include the note), notify the assigned supervisor with the note, and record it in the audit log.
- GET on the same path returns the history, newest first.

TESTS: KPIs against known data, empty company, activity limited to the company, mitigation saved with
all side effects, note not visible to customers, cross-company access. Run ./mvnw test, show the result.
```

### Frontend prompt

```text
In the Next.js repo, only when USE_BACKEND is "true":
- Point getCompanyManagementDashboardData at GET /api/company-management/dashboard, and the at-risk page
  at GET /api/company-management/at-risk.
- MitigationModal shows success without saving. Add a server action, make onSaveAction async, show
  success only after the backend confirms, and show the error otherwise. Disable the button while saving.
Check the dashboard and at-risk pages, including a reload after saving. Run npm run lint and
npm run build.
```

---

## Week 4: Governance settings, reports and AI trends

**Goal:** settings belong to one company, and reports come from real project data.

**Done when**
- [ ] Changing one company's thresholds does not affect another
- [ ] Report numbers can be traced to project rows
- [ ] Timeframe and region filters both change the results

### Backend prompt

```text
Read docs/plan/README.md and docs/plan/02-company-management.md (week 4). In <FRONTEND> read
lib/company-management/governanceSettings.ts, lib/company-management/aiTrends.ts,
lib/reports/reports.ts, lib/types/reports.ts, data/company-management/reports.json and their routes.

PART A - governance: GET/PUT /api/company-management/settings without "section"
- The Company developer adds ?section= to the same path in week 5. Structure the controller so it can
  delegate to a second service.
- Return {settings: GovernanceSettings}; PUT also returns message "Settings saved successfully". Merge
  partial nested updates. Create defaults when no row exists.
- organizationName and abn come from companies and are read-only here. activeSitesUsed is the count of
  projects not Completed. licenseTier is read-only.
- Validate: thresholds 0 or more, session timeout 5-1440, retention 30-3650. company-management may
  write; company may read.
- Settings nothing enforces yet (2FA, session timeout, SSO) are stored only. Say so in the Javadoc.

PART B - reports: GET /api/company-management/reports and the alias /api/company/reports
- Return {reports: CompanyReportsData} with the same fields.
- timeframe: "Last 30 Days", "YTD <year>" or "Q<n> <year>". The frontend's default "Q2 2026" is fixed
  text: accept any valid quarter, use the current quarter when it is missing, return 400 when invalid.
  availableTimeframes = the current quarter, the previous three, Last 30 Days and year to date.
- region filters everything, not only the regional table.
- Calculate from data: active sites, average stage duration (actual dates only), completion rate,
  scheduled against completed stages per month, stage durations against planned durations, the stage and
  region with the most delay days, and regional figures. With no data return "Not available", never a
  made-up number.
- operationalScore: 50% on-time project rate + 30% stage completion rate + 20% answered-question rate.
  Put the formula in one documented method so it can be changed.
- Save results in report_snapshots and reuse them for 15 minutes per company, timeframe and region (put
  the region in the key text). POST with a data payload is not supported: reports must not be writable
  by clients. POST {action:"refresh", timeframe, region} recalculates.

PART C - AI trends: GET/PUT /api/company-management/ai-trends
- GET {trends:[...]} for this company, most asked first. PUT {id, updates} may change only sampleAnswer
  and status, and sets lastTrained to today. Counts and rates are read-only.

Audit all writes. TESTS: company separation for governance and trends, timeframe parsing, region filter,
the score formula, empty company, read-only fields. Run ./mvnw test and show the result.
```

### Frontend prompt

```text
In the Next.js repo, only when USE_BACKEND is "true": forward the company-management settings (no
section), reports and ai-trends routes, and app/api/company/reports. Point getCompanyReports at the
backend. Replace hard-coded "Q2 2026" defaults with the timeframe the backend returns, and build the
filter from availableTimeframes. In the settings page make licence tier, organisation name and ABN
read-only. Check each filter in the browser. Run npm run lint and npm run build.
```

---

## Week 5: Customer insights, workload and defects

**Goal:** management can answer questions, move work and track defects.

**Done when**
- [ ] A management reply appears in the customer's notifications
- [ ] Reassigning removes the old supervisor's access immediately
- [ ] A defect reported by a customer appears here

### Backend prompt

```text
Read docs/plan/README.md and docs/plan/02-company-management.md (week 5). Read the question, defect,
project and notification services: call them and do not duplicate their rules. In <FRONTEND> read
lib/company/actions.ts, lib/company/companyProjects.ts, lib/company/companyDefects.ts,
InsightsClient.tsx, WorkloadClient.tsx, WarrantyClient.tsx and DefectManagementModal.tsx.
All endpoints: company and company-management, limited to their company.

1. POST /api/company-management/questions/{id}/reply {replyText} returns {projects:[Project]} as the
   screen expects. Use QuestionService so status, answer, activity and customer notification behave the
   same as a supervisor's answer. Today a management reply does not notify the customer; it must now.
2. PUT /api/company-management/projects/{id}/supervisor {supervisorId} or {supervisorName}, returning
   {projects:[Project]}. Null or "Unassigned" removes the supervisor. The screen sends a name: if two
   active supervisors share it, return 409 and ask for an id. Notify the old and new supervisor.
3. GET /api/company-management/supervisors returns {supervisors:[{id,username}]}, active and from this
   company only.
4. /api/company-management/defects using DefectService:
   - GET {defects:[{id,companyId,projectId,clientName,title,area,priority,reported,status,
     assignedSupervisor,description}]}. id is the company-unique code; projectId is like "104".
   - POST creates one; PUT /{code} changes status, priority, assignedSupervisor and description;
     DELETE /{code} returns 204.
   - The assigned supervisor must belong to this company. Notify them when assigned, and the customer
     when the status changes.
Audit all writes. TESTS: notifications for each action, access removed after reassignment, duplicate
names, defects visible across roles, cross-company access. Run ./mvnw test and show the result.
```

### Frontend prompt

```text
In the Next.js repo, only when USE_BACKEND is "true": point the project, question and defect functions
used by lib/company/actions.ts at the new endpoints, keeping the action signatures. In the workload and
warranty pages replace getUsers() with GET /api/company-management/supervisors, because getUsers returns
every company's users. Send supervisorId where the component has it. Check a reply, a reassignment and a
defect update in the browser, then log in as the affected supervisor and customer.
Run npm run lint and npm run build.
```

---

## Week 6: Scheduled jobs and hardening

**Goal:** time-based rules run by themselves, and the portal runs only on Spring.

**Done when**
- [ ] Each job can run twice without duplicate effects
- [ ] Management screens stay fast with 200 projects
- [ ] No management code reads JSON

### Backend prompt

```text
Read docs/plan/README.md and docs/plan/02-company-management.md (week 6).

PART A - package jobs
- Enable scheduling with the property stagen.jobs.enabled (on by default, off in tests). Put all
  schedules in properties and use the Australia/Melbourne timezone.
- Daily: mark_overdue_invoices(), expire_warranties(), purge_expired_sessions(),
  purge_expired_audit_logs() - these SQL functions already exist.
- Daily alerts using each company's governance_settings: projects with more unresolved delay days than
  the threshold (to management), questions unanswered past the limit (to the supervisor, and to
  management at twice the limit), defects unassigned past the limit (to management). Follow the
  escalation switches.
- Daily: publish milestone_overdue and inspection_scheduled events for the Company developer's rules.
- Two servers may run at once: use pg_try_advisory_lock on one connection, or a transaction-level lock.
- Do not repeat an alert: check for an existing notification with the same source type and id for that
  user before sending.
- One company failing must not stop the others. Log start, end, counts and duration.
- Call job methods directly in tests with a fixed Clock. Do not wait for the scheduler.

PART B - hardening for audit, governance, report, aitrend, management
- List every endpoint with allowed roles, company limit and the test proving it. Fill gaps.
- Generate 200 projects in a test. Assert query-count limits for dashboard, at-risk and reports. Use
  EXPLAIN on slow queries and add indexes in V20-V29 only where shown to help.
- Check audit coverage: list every write endpoint in the whole app that does not call AuditService and
  report it to the owning developer.
- Confirm V900 cannot load outside the dev profile.

Run ./mvnw test and show the result. List anything not fixed.
```

### Frontend prompt

```text
In the Next.js repo, after all four roles are verified with USE_BACKEND=true: remove the JSON code path
for company-management features and delete JSON files and lib functions with no remaining references.
Search for uses before deleting each one and list what you found. Do not touch users.json, sessions.json
or login code. Run npm run lint and npm run build, and open every /company-management page.
```
