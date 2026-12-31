# Supervisor role: 6-week backend plan

Role value: `supervisor`. Portal: `/supervisor/*`. Read [README.md](README.md) first.

**You also own** the project core, which every role reads. Get `ProjectAccess` right: it is what stops one customer from seeing another's build.

## Screens and endpoints

All supervisor screens go through `/api/supervisor/{resource}` and the `useSupervisorData` hook. After every change the hook reloads the data, so changes only need to return `{ success: true }` (201 for POST, 200 otherwise). Errors are read from `message`.

| Screen | Resource | Methods | Week |
|---|---|---|---|
| (all roles) | Project core | - | 1 |
| Dashboard | `dashboard` | GET | 2 |
| My Projects | `projects` | GET | 2 |
| Stage Updates | `stage-updates` | GET PUT PATCH POST | 2 |
| Delays | `delays`, `messages` | GET POST PUT PATCH DELETE; GET POST | 3 |
| Timeline | `timeline` | GET PUT PATCH | 3 |
| Documents | `documents` | GET POST PUT PATCH DELETE | 4 |
| Site Photos | `photos` | GET PUT PATCH DELETE, **POST is new** | 4 |
| Customer Questions | `questions` | GET PUT PATCH DELETE | 4 |
| Notifications | `notifications` | GET PUT PATCH DELETE | 5 |
| Warranty Assignment | `defects` | **New**, no page yet | 5 |
| Profile, Settings | `profile`, `settings` | GET PUT PATCH | 5 |
| Security tab | `security` | Stays in Next.js (passwords and sessions) | - |

The request and response rules are in `<FRONTEND>/lib/supervisor/*.ts`. PATCH behaves the same as PUT.

---

## Week 1: Project core

**Goal:** one safe way to load a project and one shared project response for all roles.

**Done when**
- [ ] Every role's access to every seeded project is tested
- [ ] `lot-104` and `tenant-lot-104` both work
- [ ] The project response matches the `Project` type field by field

### Backend prompt

```text
You are working in the Stagen Spring Boot 4.1 / Java 27 backend. Read docs/plan/README.md fully, then
V1__common.sql, V4__supervisor.sql, V7, and the security package (CurrentUser). In <FRONTEND> read
lib/types/project.ts and lib/tenant/projects.ts (toProject, getCompanyProjects, getCustomerProjects).

TASK: package project, shared by all four roles.

1. Entities and repositories: Project, ProjectAssignment, ProjectStage, ProjectStageChecklistItem,
   ProjectActivity. Map values calculated by triggers (projects.progress, projects.current_stage) as
   read-only. Use plain UUID columns between modules rather than large object graphs. No EAGER lists.
2. ProjectAccess:
   - require(CurrentUser, String code) returns the Project or throws 404.
   - findAll(CurrentUser) returns the visible projects.
   - Rules: company and company-management see their company's projects. Supervisor sees projects
     assigned to them with role supervisor. Customer sees projects where they are client_user_id or
     assigned with role customer. All of them must also match the user's company_id.
   - Compare with the SQL function user_can_access_project and explain any difference. It does not check
     the assignment's role or the company for assigned users; this class must.
   - Accept codes with and without "tenant-". Return the same 404 for "missing" and "not allowed".
3. ProjectView record matching the TypeScript Project type: id without "tenant-", clientUserId,
   clientName, address, status, progress (whole number), currentStage, startDate, estHandover
   (PROJECTED date), imageGradient, stages[{name,status,progress,checklist[{id,label,completed}]}],
   delays[{id,type,durationDays,description,date}], questions[{id,customerName,questionText,date,
   replied,replyText}], supervisorId, supervisorName, region, riskSeverity, delayDays, lastUpdate.
   Leave out empty optional fields as the current JSON does.
4. ProjectViewService.toViews(projects) loads stages, checklists, delays, questions and supervisors with
   one query each for the whole list. Never one query per project. Use simple read-only queries for
   delays and questions; full modules come later. Resolved delays count as 0 days.
5. ActivityService.record(project, stageId, title, description, type, userId). Types info, success or
   warning only.
6. common/FrontendDates as described in README section 5, fully unit tested, including "Mar 10, 2026",
   "2026-03-10", ISO timestamps, blanks and invalid text.
7. Delay type mapping between database, supervisor and company values (README section 6).

TESTS on real PostgreSQL: an access table covering each role against own, other-in-company and
other-company projects; a customer linked only by client_user_id; a customer linked only by assignment;
an exact JSON shape test; a query-count test for 20 projects. Run ./mvnw test and show the result. Finish
with a short guide for the other three developers.
```

### Frontend prompt

None this week. Join the day 5 integration check.

---

## Week 2: Projects, dashboard and stage updates

**Goal:** a supervisor can see their sites and move a build forward.

**Done when**
- [ ] Ticking checklist items changes the project's progress for the customer too
- [ ] Only the active stage can be changed, and only a finished checklist can be completed
- [ ] Completing the last stage marks the project Completed

### Backend prompt

```text
Read docs/plan/README.md and docs/plan/03-supervisor.md (week 2). In <FRONTEND> read
lib/supervisor/api.ts, lib/supervisor/projects.ts (projects, updateStage, postNote),
getSupervisorDashboardData in lib/tenant/tenantData.ts, SupervisorDashboardData in
lib/tenant/tenantTypes.ts, and the dashboard, projects and stage-updates pages.

Package supervisor, role supervisor only, projects through ProjectAccess.

1. GET /api/supervisor/projects and GET /api/supervisor/stage-updates return the same array (no
   wrapper): id is the FULL code (tenant-lot-104), lot = display_name, clientName, customerEmail, address,
   startDate, estHandover, imageGradient, progress, currentStage, status, stages, delays, questions.
2. PUT and PATCH /api/supervisor/stage-updates {tenantId, stageName, checklist?, progress?, complete?}
   - 404 if the stage does not exist. 400 "Only the active stage can be updated. Complete stages in
     order." if it is not Active.
   - checklist must contain exactly the stage's item ids, once each: otherwise 400 "Checklist does not
     match the stage". Set completed_by to the user.
   - progress is used only when the stage has no checklist, 0-100.
   - complete:true needs 100% (after flush and refresh, since a trigger calculates it), otherwise 400
     "Complete the active stage checklist first". Set the stage Completed with actual_end today, then
     make the next Pending stage Active with actual_start today.
   - Set timeline_status with the stage: completed-late when actual_end is after planned_end.
   - All stages Completed: project status Completed. Never write projects.progress directly.
   - Lock the project row so two quick saves cannot both advance a stage.
   - Record an activity "Updated <stage> stage"; on completion use type success and publish a
     stage_completed application event.
3. POST /api/supervisor/stage-updates {tenantId, text} records an activity titled "Progress note". 201.
   Text is required, up to 10000 characters.
4. GET /api/supervisor/dashboard returns SupervisorDashboardData. outstanding and nextDueLabel come from
   customer_project_financials. unansweredQuestions are oldest first, recentActivities the newest 20.
   delayAlert is the latest unresolved delay, or null.
5. Unsupported methods return 405 and unknown resources 404, both as JSON.

Record changes with AuditService if Management has merged it; otherwise add those calls in week 3.
TESTS: every rule above, double completion at the same time, progress
visible to the project's customer, unassigned project returns 404. Run ./mvnw test and show the result.
```

### Frontend prompt

```text
In the Next.js repo, only when USE_BACKEND is "true": in lib/supervisor/api.ts, after the existing
sign-in, role and origin checks, forward the resources dashboard, projects and stage-updates to
/api/supervisor/<resource>, keeping method, query and body. Use one list, BACKEND_RESOURCES, that later
weeks extend; other resources stay on JSON. "security" must always stay in Next.js. Do not change
components. Check the three pages in the browser. Run npm run lint and npm run build.
```

---

## Week 3: Delays, messages and timeline

**Goal:** delays move the finish date correctly and the customer is told.

**Done when**
- [ ] Adding a 5-day delay moves the projected date 5 days; deleting it moves it back
- [ ] The original date never changes
- [ ] The customer receives an in-app notification for a delay message

### Backend prompt

```text
Read docs/plan/README.md (sections 5 and 6, especially est_handover and projected_handover) and
docs/plan/03-supervisor.md (week 3). In <FRONTEND> read lib/supervisor/projects.ts (timelines,
updateTimeline, syncDelays, mutateDelay, delayView), lib/supervisor/communication.ts (messages,
postMessage), lib/timeline/data.ts, lib/customer/timeline.ts and the delays and timeline components.

PART A - package delay
- GET /api/supervisor/delays returns an array: id, tenantId, date, stageName, title, fromDate, toDate,
  reason, type (lower-case screen values).
- POST and PUT/PATCH {id?, tenantId, stageName, title, fromDate, toDate, reason, type}. The stage must
  exist in the project. toDate before fromDate is 400. Dates may be ISO timestamps: convert using the
  company timezone so days do not shift. On PUT, the delay must belong to tenantId.
- DELETE takes {id} in the JSON body, which the frontend already sends.
- After any change clear projects.projected_handover and set status: Completed stays Completed, any
  unresolved days gives Delayed, otherwise On Track. Do not overwrite a manual Action Required or
  At Risk status when there are still unresolved days.
- Provide DelayService.resolve(delayId, user) for week 5.
- Record an activity (type warning) titled "Delay: <title>".

PART B - messages
- GET /api/supervisor/messages: id, projectId, delayId, recipientName, recipientEmail, stageName,
  subject, body, sentAt, status.
- POST {projectId, delayId?, recipientName, recipientEmail, stageName, subject, body}. A delay must belong
  to the same project. The recipient must be a customer of this project, matched by email; otherwise 400
  "Recipient is not a customer on this project". This is stricter than today on purpose: supervisors
  should not be able to message anyone.
- Send through NotificationService, category "Delays & Alerts", source delay. Do not use the SQL function
  send_delay_notice; it does not fill the V7 columns.

PART C - package timeline, shared with the customer portal
- TimelineService.build(projects) returns the timeline structure in lib/timeline/data.ts: percentage,
  startDate, originalEstCompletion, currentProjectedCompletion, statusFlag, delayDays, stages (with
  milestones), delayLog. Dates are yyyy-MM-dd. Keep it independent of the supervisor package.
- GET /api/supervisor/timeline returns an object keyed by full project code.
- PUT/PATCH {tenantId, stages:[...]}: same stage list by id and name. End not before start. The stage
  status group must match the current status; otherwise 400 "Use Stage Updates to complete checklists and
  advance stages. Timeline edits change dates and milestones only."
- Save planned and actual dates and replace milestones. Set projected_handover from the last stage's
  actual or planned end. Never change est_handover.
- Stages without dates fall back to the project's start and handover dates in the response only.

Use AuditService for changes. TESTS: add, edit, delete and resolve moving the date both ways; original
date unchanged; a timezone edge case; message recipient rules; timeline status rule; access.
Run ./mvnw test and show the result.
```

### Frontend prompt

```text
In the Next.js repo add delays, messages and timeline to BACKEND_RESOURCES in lib/supervisor/api.ts.
DELETE requests carry a JSON body, so confirm it is forwarded. Check in the browser: log a delay from
both the Delays and Stage Updates pages, send a message, edit timeline dates, delete the delay, and
confirm the dates move and return. Run npm run lint and npm run build.
```

---

## Week 4: Documents, photos and questions

**Goal:** files are really stored and customer questions can be answered.

**Done when**
- [ ] An uploaded photo is still there after a reload
- [ ] "Internal" and "Management Only" documents never reach the customer
- [ ] An official answer notifies the customer

### Backend prompt

```text
Read docs/plan/README.md and docs/plan/03-supervisor.md (week 4), and the storage and notification
packages. In <FRONTEND> read lib/supervisor/documents.ts, lib/supervisor/communication.ts (questions,
mutateQuestion), app/(protected)/supervisor/photos/page.tsx, PhotoUploadZone.tsx and the documents and
questions components.

PART A - package document, /api/supervisor/documents
- GET array: id, projectCode, title, documentType, dateOfUpdate, visibility ("Visible to Customer",
  "Internal Team Only", "Management Only"), description, fileName, fileSize, fileType, hasFile.
- GET ?file=<id> downloads; with &preview a PDF opens inline. Send nosniff and private, no-store.
- POST multipart: projectCode, title, documentType, description, visibility, dateOfUpdate, file. Up to
  25 MB. Allowed: pdf, docx, doc, xlsx, xls, dwg, txt, pptx. Set Spring's multipart limits to match.
- PUT/PATCH {id, visibility}. DELETE {id} in the body removes the row, then the file after commit.
- DocumentService also offers a customer list that returns visibility "customer" only, for week 5.
- Record an activity ONLY when the document is visible to customers: activities appear in the customer's
  feed, and today an internal document's title is shown there. Publish a document_uploaded event.

PART B - package photo, /api/supervisor/photos
- GET array: id, projectId, stageName, url, fileName, fileSize, uploaderName, uploaderId, timestamp,
  caption. For stored files url is /api/supervisor/photos?file=<id>; otherwise the saved url (seed images).
- GET ?file=<id> streams the image inline.
- POST (new) multipart: projectId, stageName, caption?, files (1-10). jpeg, png or webp, up to 10 MB each.
  Check the real content, not only the extension. All files are saved or none are. 201.
- PUT/PATCH as JSON {id, caption}; as multipart {id, file} replaces the image. DELETE {id}.
- One activity per upload, for example "Added 3 photos to Frame".

PART C - package question, /api/supervisor/questions
- GET array exactly as questions() builds it, including comments, likes and isLiked. Newest first.
- PUT/PATCH {id, answerText?, notifyCustomer?, commentText?, isOfficialAnswer?, like?, commentId?} as in
  mutateQuestion: an official answer sets ANSWERED and replaces the previous official comment; likes are
  one per user and safe to repeat.
- DELETE {id}.
- QuestionService must be usable by management replies and customer questions in week 5:
  ask(project, customer, category, title, details), answer(question, user, text, notify), list(projects).
- Notify the customer when notifyCustomer is true, source question. A new question notifies the
  project's supervisor when the company setting notify_supervisor_on_new_question is on.
- Today the answer text is added to the activity feed. Keep that: only this project's users see it.

Use AuditService. TESTS: file round trip, disguised file types, visibility, no activity for internal
documents, replacing an official answer, repeated likes, access for every file download.
Run ./mvnw test and show the result.
```

### Frontend prompt

```text
In the Next.js repo add documents, photos and questions to BACKEND_RESOURCES. File downloads must be
passed through as streams with their headers.
Photos are not saved today: PhotoUploadZone.tsx fakes progress and creates browser-only previews, and
handleReplacePhoto in the photos page does the same. When USE_BACKEND is "true", send the files as
FormData (POST to upload, PUT to replace), show success only after the server confirms, reload the list,
and remove the localUploads workaround. FormData must not have a Content-Type header set by hand.
Release preview URLs after use. Check upload, reload, caption, replace and delete, a document
upload and download, and answering a question. Run npm run lint and npm run build.
```

---

## Week 5: Notifications, defects, profile and settings

**Goal:** every supervisor screen runs on Spring.

**Done when**
- [ ] Replying to a question notification answers the question
- [ ] Resolving a delay notification updates the finish date
- [ ] A changed email address still works for login

### Backend prompt

```text
Read docs/plan/README.md and docs/plan/03-supervisor.md (week 5), and the notification and defect
packages. In <FRONTEND> read lib/supervisor/communication.ts (notifications, mutateNotification) and
lib/supervisor/account.ts, plus the notification, profile and setting components.

PART A - /api/supervisor/notifications, using NotificationService
- GET array: id, title, description, time, category, read, lot, clientName, priority, resolved, replyText.
- PUT/PATCH {all:true} marks all read. {id, read?, resolved?, replyText?}: replyText needs a linked
  question (otherwise 400 "No linked question to reply to") and calls QuestionService.answer with
  notify = true. resolved:true on a delay calls DelayService.resolve. DELETE {id}.
- Everything in one transaction. Another user's notification is 404. Check project access again when
  replying or resolving, because the supervisor may have been reassigned since.

PART B - /api/supervisor/defects (new)
- GET defects on assigned projects, or assigned to this supervisor on a project they can still access.
  PUT {id, status?, note?}: open, in-progress, resolved. Use DefectService. Notify the customer when the
  status changes. Supervisors cannot delete defects.

PART C - /api/supervisor/profile and /settings
- Profile GET: avatar, availability, personalInfo, professionalInfo, certifications, from users,
  user_profiles, supervisor_profiles, supervisor_certifications.
- Profile PUT/PATCH takes any of availability, personalInfo, professionalInfo, certifications. Email used
  by someone else is 409 "Email is already in use". Certifications replace the list, matched by id;
  fileContent is base64 up to 10 MB decoded: move it to FileStorage and do not keep it in the database.
  A supervisor must not be able to set VERIFIED themselves: keep the existing status, or use PENDING.
- GET /api/supervisor/profile/certifications/{id}/file downloads one of their own files.
- Return {success:true, user:{id, username, email}} from profile updates so Next.js can update the login.
- Settings GET: general, notifications, site_preferences, security. Defaults as in account.ts.
  PUT {section, values}: reject unknown keys. Columns: user_settings, notification_prefs jsonb for the
  supervisor-only switches, supervisor_profiles.site_preferences and office_branch.

Use AuditService for profile changes. TESTS: reply and resolve flows, reassigned supervisor, duplicate
email, self-verification blocked, unknown settings keys, access. Run ./mvnw test and show the result.
```

### Frontend prompt

```text
In the Next.js repo add notifications, profile, settings and defects to BACKEND_RESOURCES. "security"
stays in Next.js.
- After a successful profile update, mirror the returned username and email into users.json with
  lib/auth/credentialStore.ts. If that fails, restore the old values in the backend and return an error.
- Download certification files from the new file route instead of fileContent in the profile.
- Create app/(protected)/supervisor/warranty/page.tsx: the menu already links to it but it does not
  exist. List defects with project, area, priority, reported date and status, and allow status changes.
  Reuse useSupervisorData, DataState and the styles of the delays page. Include loading, empty and error
  states and a loading.tsx like the other pages.
Check: change the email, sign out, sign in with the new one. Run npm run lint and npm run build.
```

---

## Week 6: Hardening and cutover

**Goal:** the supervisor portal runs only on Spring, and project access is proven safe.

**Done when**
- [ ] The access table covers every endpoint that takes a project, stage, file or record ID
- [ ] The full supervisor day works end to end
- [ ] No supervisor code reads JSON

### Backend prompt

```text
Read docs/plan/README.md and docs/plan/03-supervisor.md. Harden project, delay, timeline, document, photo,
question and supervisor. Add no features.

1. Access review: for every endpoint in the whole app that accepts a project code or a child id (stage,
   delay, message, document, photo, question, comment, notification, invoice, defect), show how access is
   checked and which test proves it. Pay attention to child ids sent with a different project's code.
   Report gaps in other roles' modules to their owners.
2. End-to-end test on real PostgreSQL: company creates and assigns a project; supervisor completes a
   stage, logs a delay, messages the customer, uploads a photo and an internal document, answers a
   question; then check exactly what the customer can and cannot see.
3. Concurrency: completing the same stage twice, two delays at once, editing the timeline while adding a
   delay. No lost updates and no 500s.
4. Files: path traversal in names, very long names, empty files, wrong content, missing file on disk (404,
   not 500), and no leftover files after a rolled-back upload.
5. Query-count limits for projects, dashboard, timeline and questions with 50 projects. Add indexes in
   V30-V39 only where EXPLAIN shows they help.

Fix what you find, smallest change first. Run ./mvnw test and show the result. List anything not fixed.
```

### Frontend prompt

```text
In the Next.js repo, after all four roles are verified with USE_BACKEND=true: reduce
app/api/supervisor/[resource]/route.ts to forwarding plus the local "security" resource, and remove the
JSON code in lib/supervisor. lib/customer/store.ts and lib/company import from lib/supervisor/store.ts, so
check their uses first and agree the order with the other developers. Keep what users.json and
sessions.json need, including the write lock. Run npm run lint and npm run build, and open every
/supervisor page.
```
