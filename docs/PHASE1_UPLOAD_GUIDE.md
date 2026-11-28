# Phase 1 Upload and Deployment Guide

**Purpose:** Upload the reviewed Phase 1 documentation and database migration to private version control, then apply the migration only to the confirmed NEXUS development Supabase project.  
**Cloud changes:** None have been made. Follow this guide yourself after confirming the target project.

## 1. Phase 1 Platform Scope

| Platform | Phase 1 action |
|---|---|
| GitHub | Create a private repository and upload the approved requirements, database design, migration, and seed files. |
| Supabase | Apply the migration to an identified empty development project; load synthetic seed data there only. |
| Appsmith | No application export exists yet. Appsmith work starts in Phase 3 after the authentication/RLS path is designed. |
| n8n | No NEXUS workflow exists yet. Workflow implementation starts in Phase 4. |
| Chatwoot | Facebook and Telegram connections are already present according to the user. No Chatwoot settings are changed in Phase 1; integration work starts in Phase 5. |

## 2. Files to Put in the Private GitHub Repository

Upload the NEXUS project documents and the supabase folder from the workspace:

- AGENTS.md and README.md.
- PROJECT_AUDIT.md, REPOSITORY_AUDIT.md, DATABASE_AUDIT.md, AUTOMATION_AUDIT.md, GAP_ANALYSIS.md, RISKS.md, and PROJECT_STATUS.md.
- docs/BRD.md, docs/BUSINESS_PROCESS_WORKFLOWS.md, docs/ERD.md, docs/DATABASE_SCHEMA.md, docs/DEMO_DATA_PLAN.md, docs/IMPLEMENTATION_ROADMAP.md, docs/PLATFORM_COSTS.md, and this guide.
- supabase/migrations/20261127000000_phase1_core_schema.sql.
- supabase/migrations/20261127000100_phase1_business_rules.sql.
- supabase/seed/phase1_demo.sql.
- .gitignore.

The root also contains a UX/UI reference kit. It is not part of the CRM database migration; upload it only if you want that reference kit versioned in the same repository. Never upload credentials, .env files, browser exports with tokens, or real customer data.

## 3. Create and Populate a Private GitHub Repository

1. Sign in to GitHub and create a new repository named nexus-crm. Set visibility to Private.
2. Do not initialize a second README, license, or .gitignore in the GitHub form if you intend to upload the prepared files.
3. Open the repository and choose Add file → Upload files.
4. Drag in the listed project files and folders while preserving their paths. If GitHub rejects a batch, upload the remaining files in another batch.
5. Enter the commit message: Phase 1 business and database baseline.
6. Commit to the default branch. Confirm the repository displays docs/ and supabase/migrations/ and supabase/seed/.
7. Check the uploaded files for secrets before connecting GitHub to Supabase.

GitHub’s browser uploader supports up to 100 files per batch and 25 MiB per file. The Phase 1 file set is smaller than these limits.

## 4. Identify the Supabase Target Before Applying SQL

The organization link provided earlier does not identify a project. Open the Supabase organization and select the project intended for NEXUS. Record its project reference and whether it is Development or Production.

- Prefer a new/empty Development project for first application. Check that the organization has a free project slot before creating one.
- If selecting an existing project, inspect its Table Editor and migration history first, or export a non-secret schema for review. The current database audit does not establish that any Supabase project is empty.
- Do not paste this initial migration into an unidentified or production project.
- Do not share the database password, service-role key, or access token in chat or GitHub.

## 5. Recommended Migration Path Without Local Installation

Use the Supabase GitHub Integration so the migration file remains the source of truth:

1. In the confirmed, dedicated NEXUS Development project's Supabase Dashboard, open Project Settings → Integrations → GitHub.
2. Authorize Supabase to access the private `nexus-crm` repository and select it.
3. Set the working directory to `.` because the repository root contains `supabase/`.
4. Select the repository's default branch (normally `main`) and enable deployment from that branch for this Development project. In this guide, “production” means the main database branch of the dedicated Development project; do not connect the real business Production project.
5. Check the project reference and repository path once more, then enable the integration. Supabase should process pending migration files from the connected branch in timestamp order; if no deployment status appears, inspect the integration status before proceeding.
6. In the Supabase Dashboard deployment status/logs, confirm both migration timestamps completed successfully against the Development project.
7. In Database → Table Editor, confirm the expected tables and views exist. Inspect Database → Migrations to confirm the migration history was recorded.
8. If the integration does not show the expected repository, branch, or two migrations, stop before running anything manually. Do not mix manual remote SQL edits with later migration deployment without first recording and reconciling migration history.

Supabase documents GitHub migration deployment on all plans. Preview branches require Pro, so this Phase 1 path uses a separate Development project and deploys from its connected default GitHub branch without creating a preview branch.

## 6. Load Demo Data in the Development Project

1. Confirm the project is the Development project, the schema migration succeeded, and `store_settings.currency_code` is still `EGP` for this placeholder seed.
2. Open SQL Editor in that project and create a new query.
3. Open supabase/seed/phase1_demo.sql from the private GitHub repository, copy the full script, and paste it into the SQL Editor.
4. Review the project name shown in the Dashboard one more time, then run the seed query once.
5. Confirm the demo store, six products, four customers, three requests, and three orders appear in Table Editor.
6. Check that the confirmed demo order has active reservations and that the delivered order has a delivery attempt and cash collection.
7. Keep the seed file in GitHub as the record of the demo dataset. Do not run it against a project containing real data.

The seed file is data-only; it does not change the migration history. Do not use the SQL Editor for later schema changes after migration deployment is established.

## 7. What Is Not Uploaded in Phase 1

- No Appsmith application or datasource is uploaded; Phase 3 creates it after RLS and the signed-in user identity path are designed.
- Phase 1 needs no application environment variables. Do not put database URLs, passwords, Supabase keys, or Chatwoot/n8n tokens in GitHub; add future credentials only in the relevant platform's secret settings.
- No n8n workflow is uploaded; Phase 4 defines workflows, retry behavior, and exported credential-free files.
- Chatwoot already has Facebook and Telegram connected per the user. Phase 5 will inspect inbox IDs and webhook settings and link them to NEXUS without sending demo messages to real customers.
- No Supabase Auth password, service-role key, or production customer data is uploaded.

## 8. Current Free-Plan and Trial Constraints

The official plan pages checked on 2026-11-27 report:

- Supabase Free includes up to two active projects and a 500 MB database; low-activity Free projects may pause after seven days. It is suitable for a demo, not a guaranteed always-on production service.
- Appsmith Free supports up to five Cloud users and fits the current one-user need. Business-only features should not be required for Phase 1.
- n8n Cloud has a 14-day trial with 1,000 executions and no permanent Cloud Free plan. There is no Phase 1 workflow to upload.
- Chatwoot Cloud Hacker is free for up to two agents but lists Live Chat as its channel. The published 15-day trial excludes Facebook Messenger, while the user confirms Facebook and Telegram are currently connected on their account. Treat the existing connection as active per the user's report; check the account's current plan/entitlement before relying on continued access after any trial.

If the project must run continuously at $0, n8n Cloud and the required Chatwoot channels need a later no-cost hosting/integration decision. No paid plan or card should be enabled without the user's approval.

## 9. References

- Supabase database migrations: https://supabase.com/docs/guides/deployment/database-migrations
- Supabase GitHub deployment: https://supabase.com/docs/guides/deployment
- Supabase GitHub Integration: https://supabase.com/docs/guides/deployment/branching/github-integration
- Supabase Free plan and billing: https://supabase.com/docs/guides/platform/billing-on-supabase
- Supabase Free project pausing: https://supabase.com/docs/guides/platform/free-project-pausing
- GitHub create a repository: https://docs.github.com/en/repositories/creating-and-managing-repositories/creating-a-new-repository
- GitHub browser upload: https://docs.github.com/en/repositories/working-with-files/managing-files/adding-a-file-to-a-repository
- Appsmith pricing: https://www.appsmith.com/pricing
- n8n Cloud trial: https://support.n8n.io/article/how-do-i-cancel-my-trial
- Chatwoot pricing: https://www.chatwoot.com/pricing
- Chatwoot trial exclusions: https://app.chatwoot.com/hc/user-guide/articles/1699010044-what-we-don-t-cover-in
