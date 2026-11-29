# NEXUS CRM — Project Status

**Updated:** 2026-11-28
**Current stage:** Phase 3 Appsmith build preparation has started locally; Phase 2 Development deployment is pending.
**Cloud changes by this session:** None.

## Project constraints

- Single-store retail CRM; synthetic demo data only until real data is explicitly approved.
- Cloud-first workflow. The user manages browser uploads and cloud actions with step-by-step guidance.
- No local PostgreSQL/Supabase runtime is installed or required for the current handoff.
- No paid cloud resource, payment method, or production database is to be changed without explicit approval.
- Facebook and Telegram are connected in Chatwoot according to the user. No customer messages or integration changes were made here.

## Phase status

| Phase | Local artifacts | Cloud/runtime status |
|---|---|---|
| 0 — Technical audit | Audit and gap documents prepared earlier | Supabase, Appsmith, and n8n dashboards were not inspected in this session; platform evidence remains limited to the user's reports/links |
| 1 — Business and database architecture | BRD, workflows, ERD, schema, synthetic seed, and Phase 1 migrations exist | No confirmed project reference or migration execution evidence is recorded here |
| 2 — Auth, RLS, commission, and targets | Decisions, two additive migrations, pgTAP files, workflows, deployment guide, Appsmith auth spike, and a supplemental synthetic Phase 2 seed are prepared | Not uploaded/applied. The user asked not to run tests yet. Auth linkage, RLS results, and Appsmith session behavior remain unverified |
| 3 — Appsmith employee portal | Approved page map and local build/query guide prepared | No Appsmith Cloud app changed. Live Auth/RLS wiring waits for Phase 2 Development deployment; RTL support in the Free workspace needs a canary |
| 4 — n8n automation | Integration guide exists | No NEXUS workflow was verified or changed |
| 5 — Chatwoot integration | Connection plan exists | Facebook/Telegram connections are user-reported; webhook/API plan access is not verified |
| 6–8 — Reporting, QA, operations | Roadmap exists | Not started |

## Phase 2 files prepared

- [Approved project decisions](PROJECT_DECISIONS.md)
- [Phase 2/3 design and security matrix](docs/PHASE2_3_SECURITY_COMMISSION_DESIGN.md)
- [Auth spike worksheet](docs/APPSMITH_AUTH_SPIKE.md)
- [Deployment and handoff guide](docs/PHASE2_DEPLOYMENT_AND_TEST_GUIDE.md)
- `supabase/migrations/20261127000200_phase2_security_commission.sql`
- `supabase/migrations/20261127000300_agent_status_rpcs.sql`
- `supabase/seed/phase2_demo.sql` (active inquiry and commission fixtures; not run)
- `supabase/tests/` and manual GitHub Actions workflows

## Phase 3 local preparation

- [Appsmith build guide and page/query contract](docs/PHASE3_APPSMITH_BUILD_GUIDE.md)
- The guide uses the existing Supabase schema/RPCs and has no new database migration or dependency.
- Auth and RTL canaries, all live page bindings, and role acceptance checks remain pending; no database or app tests were run.

Phase 1 migration files were not edited. The database test workflow is manual-dispatch only and has not been run. The deployment workflow defaults to a Development-only dry-run; applying it remains an explicit user action.

## Next user step

Upload the project to a private GitHub repository and follow [the Phase 2 Deployment and Test Guide](docs/PHASE2_DEPLOYMENT_AND_TEST_GUIDE.md). Confirm the Development project reference and migration history before selecting `apply`. Send any dry-run or migration error output with credentials redacted. The Phase 3 build guide is ready for the Appsmith canaries after Phase 2 is in Development; no test workflow was run.
