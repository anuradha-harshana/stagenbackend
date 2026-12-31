# Stagen backend: 6-week plan

Replace the frontend's JSON files with this Spring Boot API, one role at a time, without changing how the screens look or behave.

| Document | Owner | Covers |
|---|---|---|
| This file | Everyone | Architecture, shared rules, schedule, ownership |
| [01-company.md](01-company.md) | Company dev | Company admin portal, users, projects, templates |
| [02-company-management.md](02-company-management.md) | Management dev | Executive portal, database changes, audit, reports |
| [03-supervisor.md](03-supervisor.md) | Supervisor dev | Site portal, project core, delays, timeline, files |
| [04-customer.md](04-customer.md) | Customer dev | Customer portal, notifications, invoices, warranty |

**How to use it**

1. Everyone reads this file once.
2. Each week, open your role document and do that week's section.
3. Paste the **backend prompt** into a coding agent opened in this repo. When it is merged, paste the **frontend prompt** into an agent opened in the Next.js repo.
4. Replace `<FRONTEND>` in the prompts with your local path to the Next.js repo (for example `D:\stagen`).
5. Check the "Done when" list yourself. Do not accept the agent's word for it.

Prompts tell the agent to read this file, so keep it up to date when a decision changes.

---

## 1. How the frontend works today

The Next.js app is its own fake backend. Data lives in `data/**/*.json` and is reached in three ways. All three have to be moved:

| Path | Example | What replaces it |
|---|---|---|
| Browser calls a Next API route | `fetch("/api/company/projects")` | The route forwards to Spring |
| Server page reads files directly | `getCompanyProjects(user.id)` in `company/projects/page.tsx` | The `lib/` function calls Spring |
| Server action | `replyToCompanyQuestionAction()` in `lib/company/actions.ts` | The action calls Spring |

So the route files alone are not the full contract. Company documents, defects, supervisor reassignment, customer profile and customer settings have **no** API route today.

Things that look finished but are not:

| Screen | Reality today |
|---|---|
| Supervisor > Site Photos | Upload and replace only create a browser preview. Nothing is saved. |
| Management > At-Risk > Log Mitigation | Shows a success message and saves nothing |
| Company > Documents and FAQ knowledge files | Only the file name and size are saved, never the file |
| Customer > Ask | Static text. No screen creates questions, so `tenant_questions.json` is empty and the supervisor's Questions page has nothing to answer |
| `/supervisor/warranty`, `/web-admin/*` | In the menu data, but the pages do not exist |

---

## 2. Architecture

```
Browser ──> Next.js (3000)                       ──> Spring Boot (8080) ──> PostgreSQL / Neon
            login, signup, sessions (JSON)            all business data
            forwards /api/* and server code
```

### Decisions made

| Topic | Decision |
|---|---|
| Frontend connection | Through Next.js. Same URLs, same JSON. The browser never calls Spring. |
| Login and signup | Stay in Next.js on `users.json` and `sessions.json` for now. **Only** these stay on JSON. |
| Final authentication | WSO2. It replaces one filter in Spring. No controller may depend on how the user was authenticated. |
| Team | One developer per role, working in parallel |

### Identity until WSO2

Next.js checks the session cookie, then calls Spring with two headers:

| Header | Value |
|---|---|
| `X-Internal-Key` | Shared secret from the `INTERNAL_API_KEY` environment variable in both apps |
| `X-User-Id` | The signed-in user's UUID |

Spring compares the key in constant time, loads the user from the `users` table, rejects anyone not `Active`, and builds a `CurrentUser(userId, companyId, role)`.

- Role and company **always** come from the database, never from a header, query or body.
- The key alone, without a user, only opens `/api/navbar` and `/api/internal/**`.
- If `INTERNAL_API_KEY` is missing, Spring must refuse to start.
- Spring must not be reachable from the public internet while this bridge is in use.

**When WSO2 arrives:** add a JWT filter that finds the user by `users.external_subject`, produce the same `CurrentUser`, delete the internal filter. Nothing else changes.

### Keeping JSON logins and the database in step

The same person exists in `users.json` (to log in) and in `users` (for everything else), with the **same UUID**.

| Event | Who does what |
|---|---|
| Company signs up | Next writes `users.json`, then calls `POST /api/internal/users`, which creates the company and its owner |
| Admin creates, edits, suspends or deletes a user | Spring first, then Next copies id, name, email, role, status and company into `users.json`. A new user's password is written only to JSON and never sent to Spring. |
| User changes name or email in their profile | Spring first, then Next copies it |
| User changes password or signs out everywhere | Next only. It then calls `POST /api/internal/users/{id}/password-changed`. |

If the second write fails, undo the first and return an error.

**Company ID rule:** in the JSON data a company's ID is its owner's user ID, and several pages pass `user.id` as the company ID. During this phase `companies.id` = the owner's `users.id`, for seeded and new companies. Spring still always reads `users.company_id`.

### Switching over

Next.js gets a `USE_BACKEND` flag. When it is `false`, everything uses JSON as today. When it is `true`, migrated areas use Spring. Do not demo a half-migrated `true` build: a project created in Spring will not appear on a page still reading JSON. The flag and the JSON code are removed in week 6.

---

## 3. Schedule

If you start Monday 4 January 2027, week 6 ends Friday 12 February 2027.

| Week | Company | Management | Supervisor | Customer |
|---|---|---|---|---|
| **1 Foundation** | Security, identity, user sync | V7 schema fixes, dev seed, test database | Project core: entities, access checks, project view | File storage, Next.js forwarding helper |
| **2** | Stage templates, project create/edit/delete | Audit log and compliance | Projects, dashboard, stage updates | Notifications and channels |
| **3** | Users, company profile, settings | Executive dashboard, at-risk, mitigations | Delays, delay messages, timeline | Dashboard, progress, invoices |
| **4** | Documents, FAQ, localisation | Governance settings, reports, AI trends | Documents, photos, questions | Timeline, warranty, defects |
| **5** | Billing, notification rules, dashboard | Customer insights, workload, defects | Notification inbox, defects, profile, settings | Documents, photos, ask a question, profile, settings |
| **6** | Hardening and cutover | Scheduled jobs, hardening | Hardening and cutover | Hardening and cutover |

### Week 1 order

Week 1 is shared, so merge order matters:

1. **Day 1-2:** Management merges V7 and the test database. Company merges security.
2. **Day 2-4:** Supervisor merges the project core on top of both. Management merges the seed.
3. **Day 1-4:** Customer builds storage and the Next.js helper. The helper needs Company's header rules above, not their code.
4. **Day 5:** Everyone together: log in to the Next.js app and load the sidebar from Spring with `USE_BACKEND=true`.

Do not start week 2 until day 5 works.

### Dependencies after week 1

| Needs | From | Ready by |
|---|---|---|
| Supervisor delay messages (w3) | Customer `NotificationService` | End of w2 |
| Everyone's change logging (w3+) | Management `AuditService` | End of w2 |
| Customer timeline (w4) | Supervisor `TimelineService` | End of w3 |
| Management insights (w5), customer ask (w5) | Supervisor `question` module | End of w4 |
| Management and supervisor defects (w5) | Customer `defect` module | End of w4 |
| Customer documents and photos (w5) | Supervisor `document`, `photo` modules | End of w4 |

If a dependency slips, code against the service interface and swap it in later. Do not build a second version.

---

## 4. Module ownership

One package per feature under `com.stagen.stagen`. Anyone may call another module's service. Only the owner changes it.

| Owner | Packages |
|---|---|
| Company | `security`, `user`, `company`, `stagetemplate`, `companydocument`, `faq`, `localisation`, `portal` |
| Management | `db/migration/V7`, `db/dev-seed`, `audit`, `governance`, `report`, `aitrend`, `management`, `jobs` |
| Supervisor | `project`, `delay`, `timeline`, `document`, `photo`, `question`, `supervisor` |
| Customer | `storage`, `notification`, `invoice`, `warranty`, `defect`, `customer` |

`common`, `config` and `navigation` are shared: change them in a small separate pull request.

### Migration numbers

| Range | Owner |
|---|---|
| V7 | Management, week 1 |
| V10-V19 | Company |
| V20-V29 | Management |
| V30-V39 | Supervisor |
| V40-V49 | Customer |
| V900+ | Development seed only (`db/dev-seed`, loaded only by the `dev` profile) |

Ranges merge out of order, so set `spring.flyway.out-of-order=true`. Never edit a migration that has been applied anywhere shared, including V1-V6.

---

## 5. Coding rules

**Structure**
- Controller (HTTP only) > service (rules, `@Transactional`) > repository. Return records, never entities.
- Constructor injection. Follow the style of the existing `navigation` package.
- Boot 4 uses Jackson 3. Annotations are still `com.fasterxml.jackson.annotation`, but `ObjectMapper` lives in `tools.jackson`. Check the Boot 4.1 documentation before adding a dependency or test annotation; many online examples are for Boot 3.

**Security**
- Get the user from `CurrentUser`. Ignore any `companyId` or `userId` the client sends. The frontend does send `?companyId=`; accept the parameter and do not use it.
- Every project lookup goes through `ProjectAccess`. A record in another company, or an unassigned project, returns **404**, not 403.
- Wrong role returns 403. Not signed in returns 401.
- Every feature needs a test proving another company's user cannot read or change the record.

**Errors**
- Throw `ApiException`. The body has the same text in both `message` and `error`, because supervisor screens read `message` and company and customer screens read `error`.

**Matching the frontend**
- The JSON shape is the contract. Before writing a DTO, open the matching `lib/` file and component in the Next.js repo and copy field names exactly.
- Keep the response wrappers: `{ projects: [...] }`, `{ project: {...} }`, `{ success: true }`, and an empty 204 where used today.

**Project IDs**

| Where | Value |
|---|---|
| `projects.id` | UUID, never sent to the frontend |
| `projects.code` | `tenant-lot-104` |
| Supervisor API, customer timeline and `tenantId` fields | `tenant-lot-104` |
| Company, management and customer `Project.id` | `lot-104` |

`ProjectAccess` accepts both forms.

**Dates**
- Store real dates. Format only in DTOs through one `FrontendDates` class: `Mar 10, 2026` for display fields, `2026-03-10` for timeline fields, ISO 8601 for timestamps. Accept all three as input. Use the English locale and the company's timezone.

**Database behaviour to know about**
- Triggers calculate stage progress, project progress and current stage. After changing checklists or stages, `flush()` and `refresh()` the project, or you will return stale numbers.
- Triggers do **not** set `projects.status`. The service does: all stages completed gives `Completed`; reopened gives `On Track`.
- The database weights progress by `project_stages.weight`; the frontend uses a plain average. Leave `weight` null on project stages so the numbers match today.
- `project_delays.duration_days` is generated. Map it as read-only.
- `projects.est_handover` is the **original** date. Delays never change it. See section 6.

**Tests**
- Services with SQL, triggers or access rules need an integration test on real PostgreSQL (Testcontainers, `postgres:18`). Mocks cannot catch schema mismatches.
- Controllers need a `@WebMvcTest` for status codes and JSON shape.
- `./mvnw test` passes before every pull request.

**Git**
- One branch per week per role, for example `supervisor/week-3-delays`. Another role's developer reviews it.

---

## 6. Database fixes in V7

The screens need these, and the current schema rejects or lacks them:

| Problem | Fix |
|---|---|
| Documents can be "Management Only"; `project_documents.visibility` allows only customer and internal | Allow `management` |
| Risk can be `Critical`; `projects.risk_severity` stops at High | Allow `Critical` |
| Payment milestones can be `pending` | Allow `pending` |
| Resolving a delay notification sets its days to zero; `project_delays` cannot record that | Add `resolved_at`. Exclude resolved delays from `project_total_delay_days` and `project_timeline_summary`. |
| Supervisors can move the projected finish by editing the timeline | Add `projects.projected_handover`. Projected finish = that value if set, otherwise `est_handover` + unresolved delay days. Logging, editing or resolving a delay clears it. |
| A delay message can exist without a delay, or go to someone without an account | On `delay_messages` make `delay_id` and `recipient_user_id` nullable; add `project_id`, `recipient_name`, `recipient_email`, `stage_name` |
| Photos have nowhere to keep an uploaded file | Add `site_photos.storage_path` |
| Supervisor alert switches (site delays, questions, uploads, weekly summary) have no columns | Add `user_settings.notification_prefs jsonb` |
| Mitigations are not stored | New table `project_mitigations` |
| Company billing, message templates and automation rules have no tables | New table `company_portal_sections (company_id, section, data jsonb)`, matching how the screen saves a whole section |

Handled in Java, not SQL:

- **Delay types.** Supervisor screens use `weather`, `permits`, `labor`; the database uses `Weather`, `Permits`, `Labor`; company screens expect `Trade Availability` for labour and `Inspections` for permits.
- **Defect codes.** `DEF-001` is unique per project in the database, but the management screen identifies defects by code across the whole company. The service issues codes that are unique per company.
- **Activity type.** The frontend writes `supervisor`, which the database rejects. Use `info`.

---

## 7. Database connection: Neon

This is the step after these documents. `application.properties` already reads `DB_URL`, `DB_USERNAME` and `DB_PASSWORD`, so connecting needs settings, not code.

1. Create a Neon project with **PostgreSQL 18**, matching `docker-compose.yml`.
2. Create one branch per developer plus one shared `development` branch. Four people migrating one database will break each other.
3. Use the **direct** connection host, not the one containing `-pooler`. Flyway takes session locks that a transaction pooler does not support.
4. Convert the connection string to JDBC form:

   ```
   DB_URL=jdbc:postgresql://<host>/<database>?sslmode=require&stringtype=unspecified
   DB_USERNAME=<user>
   DB_PASSWORD=<password>
   ```

   `stringtype=unspecified` is also set in `application.properties`, because enum, `citext` and `inet` columns fail without it.
5. The connection pool is limited to 5 by default (`DB_POOL_SIZE`). Keep it small.
6. Put the values in `.env` in the project root. The app reads it on startup and git ignores it. Never commit them.

Automated tests use Testcontainers, not Neon.

---

## 8. Definition of done, every week

- [ ] The screen works in the browser with `USE_BACKEND=true`, including after a page reload
- [ ] Response shape matches the old JSON response, compared side by side
- [ ] Tests cover success, invalid input, wrong role and another company's data
- [ ] `./mvnw test` passes; in the frontend `npm run lint` and `npm run build` pass
- [ ] Changes are written to the audit log (from week 3)
- [ ] Reviewed by another role's developer and merged

---

## 9. Risks and open decisions

| Item | Why it matters | Current plan |
|---|---|---|
| Plaintext passwords in `users.json`, committed to git | Anyone with the repo can log in as anyone | Do not host publicly or use real passwords until WSO2 is live |
| Signup accepts any `role` sent to it | Someone could sign up as a supervisor or manager | Week 1: signup creates company accounts only. Others are invited by an admin. |
| "Pay" marks an invoice as paid with no payment | False financial records | Allowed only when `stagen.payments.simulated=true`, off by default |
| Customers can create and delete invoices through the API | Same | Removed. The screen never uses it. |
| Audit logs can be edited and deleted through the API | The page calls them "immutable" | Removed. Logs are append-only. |
| "Trade Contractor" can be selected as a user role | There is no trade role or portal | **Decided:** no trades role. Return a clear 400 and remove the option from the user forms. |
| Platform admin (`/web-admin`) | Menu entries but no pages | Not in this plan |
| AI assistant | The customer Ask page is a placeholder | Customers can ask their supervisor. **Decided:** AI answers are not in this plan. |
| Email and push delivery | Screens have switches for both | **Decided:** preferences are saved; only in-app messages are delivered |
| Production file storage | Local disk does not survive redeployment | **Decided:** local storage for now, behind the `FileStorage` interface. Choose a hosted provider before going live. |

If the schedule slips, cut in this order: localisation, AI trends, report snapshots, automation rules. Do not cut access tests.
