# Stagen backend

Spring Boot 4 (Java 27) REST API for the Stagen Next.js frontend, backed by PostgreSQL.

## Run locally

```bash
docker compose up -d      # PostgreSQL on localhost:5432 (db/user/password: stagen)
./mvnw spring-boot:run    # API on http://localhost:8080
```

On startup Flyway applies `src/main/resources/db/migration` (V1–V6). Settings and their
environment variables are in `src/main/resources/application.properties`; put your own values in `.env` (see `docs/plan/README.md`, section 7).

Health check: `GET /actuator/health`

## Layout

```
com.stagen.stagen
├── config/       app properties, CORS for the Next.js origin
├── common/       ApiException + global error handler ({ "message": ... } bodies)
├── user/         users table: Role / UserStatus enums mapped to the Postgres enums
├── company/      companies table
└── navigation/   GET /api/navbar?role=...  (replaces data/navbar/navbar.json)
```

Add each feature as its own package (entity, repository, service, controller), one per
frontend area: `project`, `customer`, `supervisor`, `companymanagement`, ...

## Migrations

| File | Contents |
|---|---|
| V1__common.sql | shared tables: users, companies, projects, stages, notifications, ... |
| V2__company.sql | company admin portal |
| V3__company_management.sql | company management portal |
| V4__supervisor.sql | supervisor portal |
| V5__customer.sql | customer portal |
| V6__seed_navigation.sql | sidebar menu items per role |

Never edit a migration that has been applied; add a new `V7__...sql` instead.

## Authentication

Handled by WSO2 Identity Server; not integrated yet. Endpoints are currently open.
`users.external_subject` is reserved for the WSO2 `sub` claim.
