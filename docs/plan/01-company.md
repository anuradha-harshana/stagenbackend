# Company role: 6-week backend plan

Role value: `company`. Portal: `/company/*`. Read [README.md](README.md) first.

**You also own** security, users and project writing, which other roles depend on. Week 1 is the most important week in this document.

## Screens and endpoints

| Screen | Endpoint in Spring | Today | Week |
|---|---|---|---|
| (all) | Authentication, `GET /api/me`, `/api/internal/users` | Session JSON | 1 |
| Stage Templates | `GET POST PUT DELETE /api/company/stages` | Route | 2 |
| Projects | `GET POST PUT DELETE /api/company/projects` | Route + server page | 2 |
| Users | `GET POST PUT DELETE /api/company/users` | Route | 3 |
| Profile | `GET PUT /api/company/profile` | Route + server page | 3 |
| Settings (branding) | `GET PUT POST /api/company/settings` | Route + layout | 3 |
| Documents | `GET POST /api/company/documents`, `PUT DELETE /{id}`, `GET /{id}/file` | Server action | 4 |
| FAQ & AI Knowledge | `GET POST PUT DELETE /api/company/faq` | Route + server page | 4 |
| Localisation | `GET POST PUT DELETE /api/company/localisation` | Route + server page | 4 |
| Billing, Notifications | `GET PUT /api/company-management/settings?section=` | Route | 5 |
| Dashboard | `GET /api/company/projects?view=dashboard` | Route | 5 |
| Audit Logs | `GET /api/company-management/audit` | Route | Built by Management, week 2 |

`company-management` users may also call the projects, stages and users endpoints: their pages reuse these screens. `/api/company-management/users` is an alias of `/api/company/users`.

---

## Week 1: Security and identity

**Goal:** Spring knows who is calling, and every other developer can write `CurrentUser user` in a controller.

**Done when**
- [ ] No key, wrong key, unknown user and suspended user all return 401 as JSON
- [ ] Wrong role returns 403 as JSON, not 500
- [ ] `GET /api/me` returns the seeded supervisor when given their ID
- [ ] A new company signup creates a company and an owner with the same ID
- [ ] The app refuses to start without `INTERNAL_API_KEY`

### Backend prompt

```text
You are working in the Stagen Spring Boot 4.1 / Java 27 backend. Read docs/plan/README.md fully,
especially section 2 (identity) and section 5 (coding rules), then the existing user, company, common,
config and navigation packages. Check Spring Boot 4.1 and Spring Security 7 docs before adding
dependencies; do not rely on Boot 3 examples.

TASK: build the authentication layer every other developer will depend on.

1. Add spring-boot-starter-security and the matching security test dependency.
2. Create package com.stagen.stagen.security:
   - CurrentUser record: userId, companyId, role, username, email. companyId may be null only for admin.
   - InternalAuthFilter: reads X-Internal-Key and X-User-Id. Compare the key with
     MessageDigest.isEqual. Load the user from UserRepository. Require UserStatus.ACTIVE. Set an
     Authentication with authority role.authority(). A valid key without X-User-Id gets only the
     authority INTERNAL. An invalid UUID is 401, not 500.
   - Make CurrentUser injectable as a controller parameter (@AuthenticationPrincipal or an argument
     resolver). Controllers must not know which filter ran, because WSO2 JWT replaces it later.
   - SecurityConfig: stateless, CSRF off, form login and basic off. Permit /actuator/health.
     /api/navbar and /api/internal/** need INTERNAL or, for navbar, any signed-in user; a normal
     signed-in user must NOT reach /api/internal/**. /api/supervisor/** needs supervisor,
     /api/customer/** needs customer, /api/company/** and /api/company-management/** need company or
     company-management. Everything else needs authentication. Enable method security.
   - Property stagen.security.internal-api-key=${INTERNAL_API_KEY:}. Fail startup with a clear message
     when blank. Give tests their own value. Document it in README.md.
3. Update common:
   - ErrorResponse returns the same text in both "message" and "error"; keep "errors" for fields.
   - 401 and 403 raised inside the security chain return the same JSON body.
   - GlobalExceptionHandler must map AccessDeniedException to 403 (today it would become 500),
     DataIntegrityViolationException to 409 without leaking SQL, and upload-too-large to 413.
4. User sync, INTERNAL only:
   - POST /api/internal/users {id, username, email, role}: role must be "company". In one
     transaction create companies(id = the user's id, name = username) and an Active user with that
     id. Same id twice returns the existing user. Email used by another id is 409.
   - POST /api/internal/users/{id}/password-changed: set user_profiles.password_updated_at, creating
     the profile row if missing.
   - Company and User currently generate their ids. Support caller-supplied ids safely
     (Persistable or a native insert) and explain which you chose.
5. GET /api/me returns UserResponse.

TESTS: MockMvc tests for every "Done when" item in docs/plan/01-company.md week 1. The existing
NavigationControllerTest will start failing with 401; fix its setup, do not weaken security.

Do not store, accept or log passwords. Do not build JWT support. Run ./mvnw test and show the result.
Finish with a short summary and an example controller method using CurrentUser.
```

### Frontend prompt

```text
You are in the Stagen Next.js repo. Read AGENTS.md and the Next.js docs it points to. Uses
lib/backend/client.ts from the Customer developer's week 1 task; if it is missing, stop and say so.

When USE_BACKEND is "true":
1. app/api/register/route.ts: accept only role "company" and return 403 for any other role (do this
   when the flag is off too). Apply registerSchema from lib/register/validation.ts on the server. After
   saving to users.json, call POST /api/internal/users with id, username, email and role. If that
   fails, remove the new user from users.json and return an error. Never return the password in the
   response; it is returned today.
2. After a successful password change in lib/customer/customerProfile.ts and lib/supervisor/account.ts,
   call POST /api/internal/users/{id}/password-changed. Log a failure but do not fail the change.
Login, sessions and logout stay on JSON. Do not send passwords to the backend.
Run npm run lint and npm run build.
```

---

## Week 2: Stage templates and projects

**Goal:** projects can be created, edited, assigned and deleted from PostgreSQL.

**Done when**
- [ ] Creating a project in the browser shows it on the supervisor's list after assignment
- [ ] Editing keeps checklist completion, delays and questions
- [ ] Saving a delayed project without touching the date does not push the date out again
- [ ] Another company's supervisor or customer cannot be assigned

### Backend prompt

```text
Read docs/plan/README.md and docs/plan/01-company.md (week 2). Also read the project package
(ProjectAccess, ProjectView, ProjectViewService) built in week 1, and in the Next.js repo at <FRONTEND>:
app/api/company/stages/route.ts, app/api/company/projects/route.ts, lib/company/company.ts,
lib/tenant/projects.ts, lib/types/project.ts, components/company/projects/project-form-modal.tsx.
Match request and response JSON exactly.

PART A - package stagetemplate, /api/company/stages (company, company-management)
- GET returns {stages:[{id,name,description,weight,checklist:[{id,label}]}]} from the company's
  default template, ordered by position. Create an empty default template on first write.
- POST a stage: 201 {stage}. Name required, weight 0-100.
- PUT has two forms: {order:[ids]} reorders and must contain exactly the current ids;
  {stageId, stage} updates one stage and replaces its checklist, keeping ids that still exist.
- UNIQUE (template_id, position) is not deferrable, so reorder in two steps or it will fail.
- DELETE ?stageId= removes a stage; with &checklistId= removes only that item. 204, or 404.

PART B - project writing, /api/company/projects (company, company-management)
- GET returns {projects:[Project]} using ProjectViewService. Leave ?view=dashboard returning 501 with a
  message until week 5.
- POST and PUT take {project, tenant, stages, timeline, assignment}. Validate as payloadSchema does in
  route.ts: client name, address, valid dates, handover not before start, at least one stage, unique
  stage names, stage status and progress ranges. Ignore the timeline block and all client-supplied
  progress, current_stage and company ids; the database calculates them.
- POST generates code "tenant-lot-" + UUID and ignores the id sent. 201 {project}.
- PUT finds the project through ProjectAccess. Match stages by name and checklist items by id so that
  completion data, planned dates and milestones survive. Checklist ids from templates are not project
  item ids: treat unknown ids as new items. Remove stages that are no longer sent.
- Leave project_stages.weight null (README section 5). Derive region from the address (VIC, NSW, QLD,
  WA, SA).
- Handover date: the form sends back the PROJECTED date. If it equals the current projected date,
  change nothing. If different, set projects.projected_handover and leave est_handover alone.
  Only POST sets est_handover.
- assignment null removes the supervisor. Otherwise the user must be an Active supervisor of this
  company. Keep one supervisor per project. client_user_id must be a customer of this company; update
  projects.client_user_id and the customer row in project_assignments together.
- Status: Completed when all stages are completed; if previously Completed and reopened, On Track;
  otherwise the submitted status.
- DELETE ?projectId= accepts lot-x or tenant-lot-x. 204 or 404.
- Do everything in one transaction; flush and refresh before building the response.

TESTS: integration tests on real PostgreSQL for create, edit preserving completion, reorder, delete,
the handover rule on a delayed project, and cross-company access and assignment.
Run ./mvnw test and show the result.
```

### Frontend prompt

```text
In the Next.js repo, using lib/backend/client.ts and only when USE_BACKEND is "true":
- Forward app/api/company/stages/route.ts and app/api/company/projects/route.ts to the backend.
- Make getCompanyProjects in lib/tenant/projects.ts call GET /api/company/projects. It is used by the
  company and company-management project pages and lib/company/actions.ts, so keep its signature. The
  companyId argument is ignored by the backend.
- Keep the JSON code path when the flag is off. Do not change components.
Verify create, edit, reassign and delete in the browser, then run npm run lint and npm run build.
```

---

## Week 3: Users, profile and branding

**Goal:** an admin can manage people, and those people can still log in.

**Done when**
- [ ] A user created here can log in, and cannot log in once suspended
- [ ] The company owner cannot be deleted, suspended or demoted
- [ ] Changing the timezone in Settings also shows in Profile and Localisation
- [ ] The sidebar shows the new logo and company name

### Backend prompt

```text
Read docs/plan/README.md (section 2 on keeping logins in step) and docs/plan/01-company.md (week 3).
In <FRONTEND> read lib/company/organizationUsers.ts, lib/users/userProfiles.ts,
lib/company/companyProfile.ts, lib/company/companySettings.ts and their routes under app/api/company.

PART A - users: /api/company/users, also mapped at /api/company-management/users
- GET {users:[OrganizationUser]}: id, companyId, name, email, role, phone, status, avatarBg, lastActive,
  assignedProjects (codes), assignedProjectsCount. The organization_users view gives most of this but
  misses projects linked only through projects.client_user_id; include them.
- Role labels: company = "Company Admin", company-management = "Executive Management",
  supervisor = "Site Supervisor", customer = "Customer". "Trade Contractor" returns 400 "Trade accounts
  are not supported".
- POST creates users, user_profiles and user_settings, plus supervisor_profiles or
  customer_preferences for those roles, then assignments. 201 {user}. Ignore any password field and
  never log the body. Duplicate email: 400 "Email already exists. Edit the existing user instead."
- PUT {id, updates} merges partial updates. If assignedProjects is absent, leave assignments alone.
- assignedProjects accepts codes with or without "tenant-" and display names, ignoring case. Unknown
  project is 400. Assigning a supervisor or customer replaces the current one on that project.
- DELETE ?id= returns 204. The owner (user id = company id) cannot be deleted, suspended or demoted:
  400. A user cannot delete themselves.
- company-management users must not create, edit or delete company admins, or promote anyone to
  company admin: 403.

PART B - profile and settings
- GET/PUT /api/company/profile (company): CompanyProfileData, from companies + company_profiles.
- GET/PUT/POST /api/company/settings (company): CompanySettingsData, from company_branding, without
  "portal". GET must also allow company-management.
- Partial updates keep missing fields. Validate hex colours, URLs, email and timezone (a valid ZoneId).
- logo may be a data URL. Accept only png, jpeg and webp images up to 2 MB; reject svg.
- Shared values have one source each: name and abn in companies; logo and timezone written to both
  company_profiles and company_branding in the same transaction; company_localisation timezone and
  currency labels updated as companySettings.ts and companyProfile.ts do today.
- Do NOT copy one existing behaviour: changing the company name also renames management users. That is
  a bug. Update only the owner's username.

Record create, update, suspend, delete and settings changes with AuditService.
TESTS: owner protection, management limits, duplicate email, assignment replacement, cross-company
access, shared timezone. Run ./mvnw test and show the result.
```

### Frontend prompt

```text
In the Next.js repo, only when USE_BACKEND is "true":
- app/api/company/users/route.ts and app/api/company-management/users/route.ts: call the backend first,
  then mirror into data/users/users.json. Create one helper, lib/auth/credentialStore.ts, with
  upsertCredential and removeCredential, reusing the existing write lock. On POST require a password of
  at least 8 characters, remove it from the body sent to the backend, and store it only in JSON. If the
  JSON write fails after a create, delete the backend user and return an error. On delete also remove
  the user's sessions.
- Forward app/api/company/profile and app/api/company/settings. Point getCompanyProfile and
  getCompanySettings at the backend, because the company layout uses them. When the profile PUT changes
  the owner's name or email, mirror that too.
- There is no trades role: remove "Trade Contractor" from the role choices on both users pages and "Trade"
  from the document visibility choices.
Verify: create a supervisor, log in as them, suspend them, confirm login fails.
Run npm run lint and npm run build.
```

---

## Week 4: Documents, FAQ and localisation

**Goal:** real files can be uploaded and downloaded; knowledge and translations are stored.

**Done when**
- [ ] An uploaded PDF downloads again unchanged
- [ ] A role not in "Visible to" gets 404 for the file
- [ ] FAQ and translation edits survive a reload

### Backend prompt

```text
Read docs/plan/README.md and docs/plan/01-company.md (week 4). Read the storage package. In <FRONTEND>
read lib/company/companyDocuments.ts, lib/company/faq.ts, lib/company/localisation.ts, the faq and
localisation routes, and components/company/documents/CompanyUploadDocumentModal.tsx.

PART A - companydocument, /api/company/documents
- GET {documents:[{id,name,category,visibleTo,uploadDate,fileName,fileSize,fileType,description,
  hasFile}]}. Company admins see all; other roles see only documents visible to them.
- POST multipart: file + name, category, visibleTo (repeated), description. 201 {document}.
- PUT /{id} updates details. DELETE /{id} removes the row, then the file after commit.
- GET /{id}/file streams the file as an attachment with nosniff and private, no-store.
- visible_to is user_role[]; null means "All Roles". Map Admin=company, Management=company-management,
  Supervisor=supervisor, Customer=customer. "Trade" returns 400.
- Only company admins write. Reads must work for supervisor and customer too, so the security rule for
  this path needs an exception; add it narrowly and test it.
- Return sizes as text such as "2.4 MB".

PART B - faq, /api/company/faq (company)
- GET {companyId, faqs, guardrails, documents:[{name,size,uploadedAt}]}.
- POST has three forms: {guardrails:[...]} replaces the list; {documents:[...]} replaces the list of
  knowledge document details; otherwise it creates an entry, 201 {faq}.
- PUT updates an entry {faq}. DELETE ?id= returns 204 or 404. Newest first.

PART C - localisation, /api/company/localisation (company)
- GET {companyId, settings, translationKeys, updatedAt}. Create defaults as DEFAULT_SETTINGS does.
- Translation keys use fields enAU, zhCN, viVN, esES; store them as rows in translation_values with
  locales en-AU, zh-CN, vi-VN, es-ES. Empty text means no row.
- POST {settings:{...}} merges settings, otherwise creates a key: 201 {key}. PUT {key}. DELETE ?id= 204.
- Duplicate key name in a company is 409.

Use AuditService for writes. TESTS: visibility for each role, file round trip, rejected file types,
the three FAQ forms, locale mapping, cross-company access. Run ./mvnw test and show the result.
```

### Frontend prompt

```text
In the Next.js repo, only when USE_BACKEND is "true":
- Point the four document functions in lib/company/companyDocuments.ts at the backend. The upload modal
  currently saves only file details: pass the real File through as FormData. Add
  app/api/company/documents/route.ts and app/api/company/documents/[id]/file/route.ts to forward upload
  and download, and make the table's download button use the file route when hasFile is true.
- On failed upload show an error. Today CompanyDocumentsOverview adds the document to the list anyway.
- Forward the faq and localisation routes, and point getCompanyFaqData and getCompanyLocalisationData
  at the backend.
Verify upload, download and reload in the browser. Run npm run lint and npm run build.
```

---

## Week 5: Billing, notification rules and dashboard

**Goal:** the last company screens work, and automation rules actually send notifications.

**Done when**
- [ ] The dashboard numbers match a manual count of the seed data
- [ ] An active "stage completed" rule notifies the project's customer
- [ ] No full card number can be stored

### Backend prompt

```text
Read docs/plan/README.md and docs/plan/01-company.md (week 5). In <FRONTEND> read
app/api/company-management/settings/route.ts, components/supervisor/useSupervisorData.tsx
(useCompanySection), components/company/billing/types.ts, components/company/notifications/types.ts,
getCompanyDashboard in lib/company/company.ts, and CompanyDashboardClient.tsx.

PART A - portal, GET/PUT /api/company-management/settings?section=billing|notifications|profile
- Management owns the same path without "section" (governance). Agree with them on one controller that
  delegates to two services.
- Response {data: ...}, or {data: null} when nothing is saved. Store JSON in company_portal_sections.
- Convert to typed records before saving; do not store arbitrary JSON. Limit the size to 256 KB.
- billing: plan, paymentMethod {brand,last4,expMonth,expYear,cardholderName}, licences, invoices,
  nextRenewal, plans. last4 must be exactly 4 digits or empty. Reject any field that looks like a full
  card number. Only company may write billing. The client must not be able to change invoices, plans or
  licences.used: take those from the server. licences.used = projects not Completed.
- notifications: templates and rules. A rule must reference an existing template.

PART B - automation rules
- Publish Spring application events from the services that own them: stage_completed,
  document_uploaded, invoice_issued, warranty_claim_submitted. Ask the owning developer to review the
  one-line publish call in their service. milestone_overdue and inspection_scheduled come from the
  week 6 daily job.
- On an event, after commit, find active rules, fill template variables, and call NotificationService
  for the target roles on that project. In-app channel only; log that email and push are not delivered.
- Unknown variables become empty text. A rule failure must not undo the original change.
- delayMinutes: support 0 only and return 400 otherwise, until a queue exists.

PART C - GET /api/company/projects?view=dashboard (company, company-management)
- Return exactly what getCompanyDashboard returns: the management dashboard data (reuse Management's
  DashboardService from week 3) plus questions, defects, warranties, invoices, totalUsers, subscription.
  Do not calculate the shared numbers twice.
- Use set-based queries, not one query per project.

TESTS: card validation, protected billing fields, one full rule run from event to notification, rule
failure isolation, dashboard shape, cross-company access. Run ./mvnw test and show the result.
```

### Frontend prompt

```text
In the Next.js repo, only when USE_BACKEND is "true": forward app/api/company-management/settings (with
its query string) and the ?view=dashboard case of app/api/company/projects. Point
getCompanyPortalSection, saveCompanyPortalSection and getCompanyDashboard at the backend. Check the
Billing, Notifications, Dashboard, management Billing and Customer Insights pages, which share this
data. If AddRuleModal allows a delay, limit it to "immediately". Run npm run lint and npm run build.
```

---

## Week 6: Hardening and cutover

**Goal:** the company portal runs only on Spring.

**Done when**
- [ ] Every company screen works after clearing the database and seeding again
- [ ] No company code reads JSON except `users.json` and `sessions.json`
- [ ] The access review has no open findings

### Backend prompt

```text
Read docs/plan/README.md and docs/plan/01-company.md. Harden the company modules (security, user,
company, stagetemplate, companydocument, faq, localisation, portal). Add no features.

1. Access review: list every endpoint in these packages with allowed roles, how the company is limited,
   and the test that proves it. Add any missing test. Include /api/internal/**.
2. Add one test that finds all registered /api/** routes and asserts each returns 401 without
   credentials, so new endpoints cannot be added unprotected.
3. Look for N+1 queries on the project list, user list and dashboard. Assert a query-count limit for 50
   projects.
4. Check concurrent edits: two project saves at once, two users created with the same email. Return a
   clean 409, never 500.
5. Confirm logs contain no passwords, internal keys or request bodies.
6. Write docs/wso2-migration.md: how to swap InternalAuthFilter for JWT validation, link users through
   external_subject (WSO2 "sub" may not be a UUID, and the current Next.js callback uses it as the user
   id), and retire users.json. Describe only; do not implement.

Fix what you find, smallest change first. Run ./mvnw test and show the result. List anything not fixed.
```

### Frontend prompt

```text
In the Next.js repo, after all four roles are verified with USE_BACKEND=true: remove the JSON code path
for company features, and delete company JSON files and lib functions with no remaining references.
Before deleting each file, search for its uses and list what you found. Keep data/users/users.json,
data/sessions/sessions.json and everything login and signup need. Do this in one pull request that can
be reverted. Run npm run lint and npm run build, and open every /company page.
```
