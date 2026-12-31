# Customer role: 6-week backend plan

Role value: `customer`. Portal: `/customer/*`. Read [README.md](README.md) first.

**You also own** file storage, notifications and the Next.js forwarding helper, which the other three roles use. Customers are the only outside users of the platform, so this role has the strictest access rules.

## Screens and endpoints

| Screen | Endpoint in Spring | Today | Week |
|---|---|---|---|
| (all) | `FileStorage`, `lib/backend/client.ts` in Next.js | - | 1 |
| Notifications | `GET POST PUT PATCH DELETE /api/customer/notifications`, `/channels` | Route + server page | 2 |
| Dashboard, Progress | `GET /api/customer/projects`, `/activities`, `/photos` | Server pages | 3 |
| Invoices & Payments | `GET POST PUT /api/customer/invoices` | Route | 3 |
| Timeline | `GET /api/customer/timeline` | Route | 4 |
| Warranty & Maintenance | `GET POST PUT DELETE /api/customer/warranty` | Route | 4 |
| Photos & Documents | `GET /api/customer/documents`, file downloads | Server page | 5 |
| Ask | `GET POST /api/customer/questions` | Placeholder page | 5 |
| Profile | `GET PUT /api/customer/profile` | Server page + action | 5 |
| Settings | `GET PUT /api/customer/settings`, `GET /export` | Server page + action | 5 |
| Change password | Stays in Next.js | Server action | - |

Errors are read from `error` on these screens, and from `message` on the timeline. The shared error body has both.

---

## Week 1: File storage and the Next.js helper

**Goal:** one safe place for files, and one safe way for Next.js to call Spring.

**Done when**
- [ ] A saved file reads back identical, and a path outside the storage folder is impossible
- [ ] The sidebar loads from Spring with `USE_BACKEND=true` and from JSON with `false`
- [ ] The internal key never reaches the browser

### Backend prompt

```text
You are working in the Stagen Spring Boot 4.1 / Java 27 backend. Read docs/plan/README.md fully.

TASK: package storage, used by four other modules.

1. FileStorage interface: store(category, companyId, originalName, contentType, InputStream) returning
   StoredFile(path, size, contentType); open(path); delete(path). It must be possible to add an S3 version
   later without changing callers.
2. LocalFileStorage: root folder from stagen.storage.root (default ./var/storage, added to .gitignore).
   Paths are <category>/<companyId>/<uuid>.<ext>, never the user's file name. Normalise and check that
   every path stays inside the root. Write to a temporary file, then move it.
3. FileValidator: allowed extensions and maximum size per use, plus a content check for pdf, png, jpeg,
   webp and Office files. Callers get 400 with a clear message.
4. Transaction helpers: remove a newly stored file if the transaction rolls back; delete a replaced or
   removed file only after commit.
5. FileResponses helper: builds a download response with a safely encoded UTF-8 file name, nosniff,
   Cache-Control: private, no-store, and inline only for pdf and images. A missing file is 404.
6. FileSizes.format(bytes) returns "850 KB" or "2.4 MB".

There is no public upload endpoint; other modules call this after checking access. Do not store file
contents in the database.

TESTS: round trip, traversal attempts ("../", absolute paths, Windows separators, encoded text), wrong
content for the extension, empty and too-large files, rollback clean-up, special characters in names.
Run ./mvnw test and show the result. Finish with a usage example for the team.
```

### Frontend prompt

```text
You are in the Stagen Next.js repo. Read AGENTS.md first: this Next.js version differs from older ones, so
read the route handler and server-only guides in node_modules/next/dist/docs. Then read
lib/auth/auth.ts, lib/supervisor/api.ts, app/api/navbar/route.ts and components/Navbar/Navbar.tsx.

TASK: lib/backend/client.ts, the only place that calls the Spring backend.

1. Environment variables, server only, never NEXT_PUBLIC_: BACKEND_URL (http://localhost:8080),
   INTERNAL_API_KEY, USE_BACKEND ("true" or "false"). Mark the file server-only so importing it in a
   client component fails the build. Add .env.example with placeholders; .gitignore currently ignores
   .env*, so add an exception for that file.
2. useBackend(): boolean.
3. backendJson<T>(path, init?): for server pages and actions. Gets the user with getCurrentUser(), sends
   X-Internal-Key and X-User-Id, uses cache: "no-store", and throws an ApiError with the backend's status
   and message. An option allows calls with the key only, for the navbar and /api/internal/users.
4. forward(request, path): for route handlers. 401 without a user. For anything except GET, reject a
   different Origin with 403, as lib/supervisor/api.ts does. Pass on method, query string, body
   (including multipart and DELETE bodies) and X-Forwarded-For. Return the status, body stream,
   Content-Type, Content-Disposition, Cache-Control and X-Content-Type-Options.
   Never pass on X-Internal-Key, X-User-Id or cookies coming from the browser. Handle 204 without a body.
5. If the backend is down return 503 with {error, message}: "Service unavailable. Please try again."
   Use a 15 second timeout, longer for uploads.
6. The path argument is always written in code. Never build it from user input without encoding.

First use: app/api/navbar/route.ts calls the backend when useBackend() is true, with the key only.

Show that a request with a forged X-User-Id header from the browser is ignored. Run npm run lint and
npm run build, and search the built client files for INTERNAL_API_KEY to confirm it is absent.
```

---

## Week 2: Notifications

**Goal:** a notification service every role can call, and a working inbox.

**Done when**
- [ ] Other modules can notify a user, or a project's customers, with one line
- [ ] Users only ever see and change their own notifications
- [ ] Channel settings survive a reload

### Backend prompt

```text
Read docs/plan/README.md and docs/plan/04-customer.md (week 2). In <FRONTEND> read
lib/customer/notifications.ts, both routes in app/api/customer/notifications, components/notifications/*,
and notify() in lib/supervisor/store.ts.

PART A - NotificationService, used by all roles
- notifyUser(userId, title, description, category, projectId, source) and
  notifyProject(projectId, targetRoles, ...), which finds the project's customers (client_user_id and
  assignments, without duplicates), its supervisor, and company or management users.
- source is a type (delay, question, defect, invoice, document, mitigation, ...) plus an id.
- A notification must join the caller's transaction, so nothing is sent for a change that rolls back.
- Do not notify the person who made the change. Respect the recipient's in-app switch and, for customers,
  notify_project_updates and notify_invoice_reminders. Email and push are saved preferences only.
- listFor(userId), markRead, markAllRead, delete, and a lookup by id AND user that week 5 of the
  supervisor plan will use.

PART B - /api/customer/notifications (customer)
- GET {notifications:[{id,title,description,time,category,read,created_at}]}, newest first, up to 200.
- Screen categories: Progress Updates, Invoices & Payments, Inspections, Warranty, System. Keep one
  mapping from internal categories (delays, questions, documents, ...); unknown becomes Progress Updates.
- time is short readable text; created_at is ISO.
- POST {action:"markAllRead"} or {all:true} returns {success:true, updatedCount}. Creating a notification
  through POST is allowed by the current route but no screen uses it: return 400.
- PUT/PATCH {id, read} or {id, updates:{read}} returns {notification}. {all:true} marks all read. Title,
  description and category cannot be changed by the user.
- DELETE ?id= or {id} in the body returns {success:true, message}. 404 if it is not theirs.
- GET/PUT/PATCH/POST /api/customer/notifications/channels returns {channels:{inApp,email,push}}, saved in
  user_settings. PUT accepts partial changes and also returns message.

TESTS: transaction rollback, no duplicates, sender not notified, switches respected, another user's
notification, mapping. Run ./mvnw test and show the result. Finish with a usage example for the team.
```

### Frontend prompt

```text
In the Next.js repo, only when USE_BACKEND is "true": forward app/api/customer/notifications/route.ts and
channels/route.ts, and point getCustomerNotifications at the backend for the server page. Keep the JSON
path when the flag is off. Check reading, mark all, delete and channel switches, each followed by a page
reload. Run npm run lint and npm run build.
```

---

## Week 3: Dashboard, progress and invoices

**Goal:** a customer sees their own build and their real balance.

**Done when**
- [ ] The customer of lot 104 sees only lot 104
- [ ] Paid, outstanding and next-due amounts match the invoices
- [ ] An invoice cannot be marked paid when simulated payments are off

### Backend prompt

```text
Read docs/plan/README.md and docs/plan/04-customer.md (week 3), and ProjectAccess, ProjectViewService and
ActivityService. In <FRONTEND> read lib/tenant/projects.ts (getCustomerProjects, getCustomerActivities,
getCustomerPhotos), lib/customer/invoices.ts, app/api/customer/invoices/route.ts, the dashboard and
progress components, and app/(protected)/customer/invoices/page.tsx.

PART A - package customer (customer role)
- GET /api/customer/projects returns {projects:[Project]} from ProjectViewService. Do not send
  riskSeverity: it is an internal rating.
- GET /api/customer/activities returns {activities:[{id,tenant_id,title,description,date,stage_id,
  stage_name,type,created_by}]} for all their projects, newest first, up to 100.
- GET /api/customer/photos returns {photos:[{id,tenant_id,stage_name,url,file_name,file_size,label,caption,
  uploader_name,timestamp}]}. For stored files url is /api/customer/photos/<id>/file. The download
  endpoint itself comes in week 5, after the photo module exists.

PART B - package invoice, /api/customer/invoices
- GET ?tenantId= (optional; default is the first project) returns {invoicesData:{tenant_id,contract_value,
  amount_paid,outstanding,next_due:{amount,label,due_date},invoices:[{id,description,date,due,amount,
  status}],payment_milestones:[{id,label,amount,date,status,pct_of_contract}]}}. Invoice id is the number,
  such as INV-001. Amounts are JSON numbers; use BigDecimal in Java.
- Totals come from customer_project_financials. outstanding is never below 0. With nothing due:
  {amount:0, label:"All Invoices Paid", due_date:"-"}. Database status Failed is shown as Pending.
- POST {action:"pay", invoiceId}, PUT {action:"pay", id}, and PUT {milestoneId, updates:{status:"paid"}}:
  * There is no payment provider. Add stagen.payments.simulated, default false, true in the dev profile.
    When false return 409 "Online payment is not available yet. Please contact your builder."
  * When true: lock the invoice, set Paid and paid_at, mark milestones linked by invoice_id (or by the
    existing name match) as paid, record the activity and audit entry marked "simulated payment", and
    notify the customer and company. Paying twice changes nothing the second time.
  * A milestone with no matching invoice cannot be paid: 400. Today it is marked paid while the balance
    does not change.
- Customers cannot create, edit or delete invoices: 403. The current route allows it.

PART C - invoices for the company
- /api/company/invoices: GET ?projectId=, POST, PUT /{id}, DELETE /{id} for company users, so invoices can
  exist without editing the database. Unique number per project, due not before issued, a Paid invoice
  cannot be changed or deleted. Publish invoice_issued and notify the customer. There is no screen yet;
  tell the team.

TESTS: totals, both payment settings, paying twice at once, customer write attempts, another customer in
the same company, decimal rounding. Run ./mvnw test and show the result.
```

### Frontend prompt

```text
In the Next.js repo, only when USE_BACKEND is "true": point getCustomerProjects, getCustomerActivities and
getCustomerPhotos at the backend, keeping their signatures, and forward app/api/customer/invoices for GET,
POST and PUT. Remove the DELETE handler and invoice creation from that route after confirming no component
uses them. Show the backend's message when payment is unavailable, including in handlePayMilestone, which
currently hides it. In the invoices page paidPct falls back to 45 when there is no data: use 0.
Check a customer with one project and one with none. Run npm run lint and npm run build.
```

---

## Week 4: Timeline, warranty and defects

**Goal:** customers can follow the schedule and report problems after handover.

**Done when**
- [ ] The customer and supervisor timelines show the same dates
- [ ] A reported defect notifies the supervisor and appears for management
- [ ] Defect codes are unique across the company, even when created at the same time

### Backend prompt

```text
Read docs/plan/README.md and docs/plan/04-customer.md (week 4), and the timeline package. In <FRONTEND>
read lib/customer/timeline.ts, lib/customer/warranty.ts, app/api/customer/warranty/route.ts,
components/Customer/Warranty/*, lib/company/companyDefects.ts and tests/customer-timeline.test.cjs.

PART A - GET /api/customer/timeline
- {projects:[{id (full code), name, address, timeline}]} using TimelineService. Do not calculate dates
  again here. Unknown delay types become "other". Make the cases in customer-timeline.test.cjs pass in
  Java where they still apply.

PART B - package defect, shared with management and supervisor
- DefectService: report, list (by project, company or supervisor), updateStatus, update, assign, delete.
- Codes are DEF-001, DEF-002, ... and unique per COMPANY. Take a transaction-level advisory lock on the
  company while choosing the next number. Do not count rows: deleted defects would cause duplicates.
- Status open, in-progress or resolved. Set resolved_at when resolved and clear it if reopened.
- A new defect is assigned to the project's supervisor when there is one. Notify that supervisor, or
  management when there is none or the priority is High. Publish warranty_claim_submitted.
- Screens identify a defect by code, so look up by code within the user's company and check project access.

PART C - package warranty, /api/customer/warranty (customer)
- GET ?tenantId= returns {warrantyData:{tenant_id, warranties, maintenance, defects}} with the fields in
  lib/customer/warranty.ts. Warranty status is Active, Expiring Soon (90 days or less left) or Expired,
  calculated from the date. period is like "6 Years"; expiry like "Dec 2031".
- POST {type:"defect", data:{title, area, description?}} returns 201 {defect, warrantyData}. Ignore
  status, reported and reported_by from the client.
- PUT {type:"defect", id, updates:{status}} returns {defect, warrantyData}. A customer may only reopen a
  resolved defect or confirm one as resolved. The screen offers other changes: return 403 with a clear
  message. Only defects reported on their own project.
- DELETE ?type=defect&id= returns 204, only while open and only if they reported it; otherwise 409 or 404.
- type warranty or maintenance: customers cannot write these: 403.

PART D - /api/company/projects/{id}/warranties and /maintenance: GET, POST, PUT, DELETE for company users,
because no screen can create them after the customer routes are closed. Tell the team no screen exists yet.

TESTS: codes under concurrent creation, status rules, notification targets, a neighbour's defect, the
Expiring Soon boundary, timeline equality with the supervisor. Run ./mvnw test and show the result.
```

### Frontend prompt

```text
In the Next.js repo, only when USE_BACKEND is "true": forward app/api/customer/timeline and
app/api/customer/warranty. In components/Customer/Warranty/DefectLog.tsx offer only what a customer may do:
report, reopen or confirm a resolved defect, and delete their own open defect. Show the backend's error text.
In the warranty page the summary counts fall back to 4 and 1 when there is no data: use 0. Check that a
reported defect shows for the project's supervisor. Run npm run lint and npm run build.
```

---

## Week 5: Documents, questions, profile and settings

**Goal:** every customer screen runs on Spring, and customers can finally ask questions.

**Done when**
- [ ] A customer can download a shared document and gets 404 for an internal one, even with its ID
- [ ] A question from the Ask page reaches the supervisor, and the answer comes back
- [ ] A changed email still works for login

### Backend prompt

```text
Read docs/plan/README.md and docs/plan/04-customer.md (week 5), and the document, photo, question and
companydocument services. In <FRONTEND> read getCustomerDocuments in lib/tenant/projects.ts,
components/Customer/Documents/*, lib/customer/customerProfile.ts, lib/customer/customerSettings.ts,
lib/customer/actions.ts, lib/types/types.ts and app/(protected)/customer/ask/page.tsx.

PART A - files (customer)
- GET /api/customer/documents returns {documents:[{id,name,type,size,date,category,url}]}: only documents
  with visibility customer on their projects. url is /api/customer/documents/<id>/file, or empty when no
  file was stored.
- GET /api/customer/documents/{id}/file and GET /api/customer/photos/{id}/file. Check project access and
  visibility on the download itself, not only in the list.

PART B - questions (customer), using QuestionService
- GET /api/customer/questions returns {questions:[{id, projectId, category, title, details, status,
  answerText, answeredAt, askedAt, comments}]} for their projects.
- POST {projectId, category, title, details} returns 201 {question}. Limit lengths, and allow at most 20
  questions per customer per day (429).
- POST /api/customer/questions/{id}/comments {content} adds a follow-up and notifies the supervisor.
- GET /api/customer/faqs returns the company's FAQ entries, read-only. Never include guardrails or
  knowledge documents.

PART C - profile and settings (customer)
- GET/PUT /api/customer/profile: CustomerProfile, from users, user_profiles and user_linked_accounts.
  Changeable: fullName, email, phone, avatarUrl, address fields, preferredLanguage, timeZone. Ignore
  userId, accountCreatedAt, passwordUpdatedAt and linkedAccounts. Email in use is 409. Create a default
  profile when missing.
- A new name must also update projects.client_name where they are the client.
- GET/PUT /api/customer/settings: CustomerSettings from user_settings and customer_preferences, merging
  partial sections. Language and timezone also update the profile. Email and push switches are the same
  values as the notification channels. twoFactorEnabled is stored but not enforced. billing.plan is
  read-only. paymentMethod is a label: reject anything containing 12 or more digits.
- GET /api/customer/settings/export returns {profile, settings}.

Use AuditService for profile changes. TESTS: direct download of internal and neighbour files, question
round trip with notifications, daily limit, read-only fields, email conflict, shared channel values.
Run ./mvnw test and show the result.
```

### Frontend prompt

```text
In the Next.js repo, only when USE_BACKEND is "true":
- Point getCustomerDocuments, getCustomerProfile, updateCustomerProfile, getCustomerSettings and
  updateCustomerSettings at the backend. Add route handlers that forward the document and photo downloads.
  Company code also uses getDefaultCustomerSettings; leave it working.
- After a profile change, mirror name and email to users.json with lib/auth/credentialStore.ts, and
  restore the backend values if that fails. Changing the password stays in Next.js.
- Build the Ask page: a form (project, category, title, details), the customer's previous questions with
  answers and follow-ups, and the company FAQ. It is currently one paragraph promising AI answers: reword
  it to say the site supervisor replies. Match the existing customer pages and shared components, with
  loading, empty and error states and labelled fields.
- The Ask page is missing from the customer menu. Add a menu entry in a new backend migration (V40-V49,
  navigation_items, icon MessageCircleQuestion) and in data/navbar/navbar.json.
Check: ask as the customer, answer as the supervisor, read the answer as the customer.
Run npm run lint and npm run build.
```

---

## Week 6: Hardening and cutover

**Goal:** the customer portal runs only on Spring, and no customer can see anyone else's data.

**Done when**
- [ ] A second customer in the same company gets 404 for every ID of the first
- [ ] The customer journey works from handover to a resolved defect
- [ ] No customer code reads JSON except for login

### Backend prompt

```text
Read docs/plan/README.md and docs/plan/04-customer.md. Harden storage, notification, invoice, warranty,
defect and customer. Add no features.

1. Isolation test: two customers in the SAME company and one in another. For every /api/customer/**
   endpoint use the other customers' real ids (project, invoice, defect, document, photo, notification,
   question, comment) and expect 404 with no difference that reveals the record exists.
2. Response review: confirm customer responses never contain risk ratings, mitigation notes, internal or
   management documents, internal storage paths, other customers' details, or staff emails beyond what the
   screens show. Check activities in particular.
3. Money: concurrent payments, rounding, an invoice deleted while being paid, contract value of zero.
4. Files: large uploads do not load fully into memory, downloads stream, leftover files are cleaned up.
   Write docs/file-storage.md describing what an S3 version of FileStorage needs; do not implement it.
5. Notifications: list and unread queries with 10,000 rows use the existing indexes (check with EXPLAIN).
6. End-to-end test: ask a question and get an answer, view a shared document, simulated payment, report a
   defect, supervisor resolves it, customer reopens it, with the correct notifications at each step.

Fix what you find, smallest change first. Run ./mvnw test and show the result. List anything not fixed.
```

### Frontend prompt

```text
In the Next.js repo, after all four roles are verified with USE_BACKEND=true: remove the JSON code path for
customer features, then, as the last step across all roles, remove the USE_BACKEND flag. Delete unused JSON
files and lib functions, searching for uses before each deletion and listing what you found. Keep
users.json, sessions.json and the code login, signup, logout and password changes need. Update README.md
with the new setup: BACKEND_URL, INTERNAL_API_KEY and starting the backend first. Run npm run lint and
npm run build, and open every /customer page plus login, signup and logout.
```
