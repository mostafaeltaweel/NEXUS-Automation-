# Phase 2 — GitHub Upload and Supabase Development Guide

**Status:** Files are prepared locally. No GitHub upload, cloud migration, database test, Auth user, or Appsmith change has been performed by this session.  
**Target:** A confirmed NEXUS Development Supabase project only. Do not run these instructions against Production or a project whose schema/history is unknown.  
**Current user instruction:** Do not run database tests yet; the user will upload and send any migration error for review.

## 1. Files included in this Phase 2 package

- `supabase/config.toml`
- `supabase/migrations/20261127000200_phase2_security_commission.sql`
- `supabase/migrations/20261127000300_agent_status_rpcs.sql`
- `supabase/tests/20261127000200_phase2_security_commission.test.sql`
- `supabase/tests/20261127000300_agent_status_rpcs.test.sql`
- `.github/workflows/supabase-development-deploy.yml`
- `.github/workflows/supabase-database-tests.yml` (manual dispatch only; not run now)
- `PROJECT_DECISIONS.md`, `docs/PHASE2_3_SECURITY_COMMISSION_DESIGN.md`, and `docs/APPSMITH_AUTH_SPIKE.md`

The two Phase 1 migration files are unchanged. No demo data is automatically pushed by the deployment workflow.

## 2. Confirm the Development project and its migration history

1. Open Supabase and select the project reserved for NEXUS Development. Record its **Reference ID** from **Project Settings → General**.
2. Confirm that this is not the Production project and that the database can safely receive the NEXUS schema.
3. Check whether Phase 1 was already applied. In the Supabase Dashboard, inspect **Database → Migrations** and the table list. If migrations were previously pasted into SQL Editor, they may exist without entries in `supabase_migrations.schema_migrations`.
4. Do not apply anything if the schema exists but migration history is missing, if tables are not the expected Phase 1 schema, or if you cannot identify the project. Send the dry-run/history output for review first; do not repair history by guessing.

If this is a new, empty Development project, the workflow will show all pending migrations. If only Phase 2 is pending, it should show the Phase 2 migrations only.

## 3. Upload the project to a private GitHub repository

This checkout already has a Git repository on `main` tracking `origin/main`; use Git to push its history instead of GitHub's browser uploader.

1. In PowerShell, go to the project and inspect the branch, remote, and staged change size:

   ```powershell
   Set-Location 'D:\Antigravity\NEXUS'
   git status -sb
   git remote -v
   git diff --cached --stat
   ```

2. Verify `origin` points to your intended **private NEXUS repository**. Do not create another remote if `origin` is already correct. If it points elsewhere or the repository is not private, stop and correct that before pushing.
3. Review the staged file list. The current staged set includes the UX/UI reference kit (`accessibility/`, `components/`, `design-systems/`, `examples/`, `frameworks/`, `scripts/`, `taste/`, `templates/`, `tokens/`, and `workflows/`) that was initialized in this project. Keep those files only if you want that reference kit versioned alongside NEXUS.
4. Check that no `.env`, password, API token, `service_role`, real customer data, browser credential export, `.superpowers/`, or Appsmith/n8n credential export is included. `.gitignore` excludes `.env` files, but review the changed-file list before committing.
5. Stage the remaining intended changes and review what will be committed:

   ```powershell
   git add -A
   git status -sb
   git diff --cached --stat
   git diff --cached --name-only
   ```

   Confirm that `.github/workflows/`, `supabase/config.toml`, all four ordered migrations, `supabase/seed/`, and the project guides are included. The UX/UI reference kit is already staged in this checkout. If you do not want it in GitHub, do not commit yet; ask for the safe unstage steps so those files stay on disk but are left out of the commit.

6. Commit and push the current branch:

   ```powershell
   git commit -m "Prepare NEXUS Phase 2 and Phase 3"
   git push origin main
   ```

   If GitHub reports a non-fast-forward error, do not force-push; send the error text for review.
7. In GitHub, verify the latest commit appears in the private repository, the four migrations are present in timestamp order, and both files under `.github/workflows/` are visible under the Actions tab.

## 4. Add GitHub Actions settings without putting secrets in files

In the private GitHub repository, open **Settings → Secrets and variables → Actions**:

1. Add repository secret `SUPABASE_ACCESS_TOKEN`. Create a scoped Supabase Personal Access Token for the single Development project. For the workflow's `supabase link` command, grant **Project Settings: Read**, **API Keys: Read**, and **API Key Secrets: Read**. Do not use a full-access token unless there is no scoped option.
2. Add repository secret `SUPABASE_DB_PASSWORD` with that project's database password. This is the Postgres database password, not a Supabase API key. Supabase does not show the original password later; if it is unknown, stop before resetting it because a reset breaks connections that still use the old password.
3. Add repository variable `SUPABASE_PROJECT_REF` with the Development project reference ID from Step 2.

Do not send these values in chat, add them to project files, or print them in a workflow. The project reference is a public identifier; the access token and database password are secrets.

## 5. Preview then apply the migrations

The workflow appears in GitHub Actions only after `.github/workflows/` has been committed and pushed to the repository's default branch.

1. In GitHub, open **Actions → Supabase Development migrations → Run workflow** on the default branch.
2. Choose `dry-run`. Inspect the output and confirm the expected project reference and pending migration filenames. The preview must not apply schema changes.
3. If the output shows an unexpected target, old migrations that were already applied, schema conflicts, or an unclear migration history, stop and send the run output for review.
4. After the dry-run is reviewed and the Development target is certain, run the workflow again. Choose `apply` and type the exact `SUPABASE_PROJECT_REF` into the confirmation field.
5. Confirm the workflow reports success for the migrations. In Supabase, inspect **Database → Migrations** and the table/view list. Phase 1 files and the two Phase 2 files should appear in timestamp order.

The workflow is manual-dispatch only and defaults to `dry-run`. The `apply` input is an explicit cloud schema change. Do not select it until the project and preview output are confirmed.

The `dry-run` is a migration preview and applies no schema changes. The separate **Supabase database tests** workflow remains unrun per the user's instruction.

## 6. Optional synthetic demo seed and Owner Auth link

Do this only after the migration succeeds, in the same Development project:

1. If the synthetic Phase 1 seed is not present, open **SQL Editor**, select this Development project, and run `supabase/seed/phase1_demo.sql` once. The seed contains synthetic names/addresses and `example.test` emails; do not run it against real data.
2. In **Authentication → Users**, create one synthetic Owner user. Keep public sign-up disabled for this internal application. Do not share the password.
3. Copy that user's Auth UID from the dashboard. If the demo seed was run, execute the following in SQL Editor after replacing the placeholder with that UID:

   ```sql
   UPDATE public.employees
   SET auth_user_id = 'AUTH-USER-UUID'
   WHERE id = '10000000-0000-4000-8000-000000000001'
     AND role = 'owner'
     AND auth_user_id IS NULL;

   SELECT id, auth_user_id, role, is_active
   FROM public.employees
   WHERE id = '10000000-0000-4000-8000-000000000001';
   ```

   The first query should update exactly one row. The second should show that the Auth UID is linked to the active Owner. If zero rows change, stop and inspect the employee table rather than creating a duplicate Owner.

4. Run `supabase/seed/phase2_demo.sql` in the same Development project's SQL Editor. It requires the Phase 1 seed, all four migrations, `demo_mode = true`, EGP, and `Africa/Cairo`. It adds one active synthetic inquiry, an example progressive commission plan, and the November 2026 target/period. It does not create commission ledger entries.
5. After the Owner can sign in to Appsmith, calculate the period through the authenticated RPC `calculate_commission_period` with `p_period_id = 83000000-0000-4000-8000-000000000001`. The sample delivered order has EGP 110 in items; the example tiers produce EGP 2.30 commission. Do not run this Owner-only RPC as an unauthenticated SQL Editor query.

## 7. Database tests — not to run yet

The test scripts use synthetic Auth identities and records. The separate GitHub Actions workflow starts an isolated local Supabase stack on a GitHub-hosted runner; it does not require PostgreSQL installed on the user's computer and does not connect to Development.

The workflow is manual-dispatch only. Per the current instruction, do not dispatch it now. When ready later, select **Actions → Supabase database tests → Run workflow**. Share the failing test name/output if it fails; redact access tokens and passwords from screenshots/logs.

These tests are a starting acceptance suite and do not prove that Appsmith is connected. The separate Appsmith auth spike must also pass before building the nine pages.

## 8. Phase 3 entry criteria

Start building Appsmith pages only after all of the following are evidenced on Development:

- The migrations are recorded in order and all expected Phase 2 tables/views/functions exist.
- The Owner Auth UID is linked to exactly one active employee profile.
- RLS allows the approved reads and blocks cross-employee data access and non-Owner writes.
- The narrow Agent status RPCs pass their allowed/denied cases before an Agent account is created.
- The Appsmith login, volatile token state, serialized refresh, logout, and cross-user RLS spike works.

Until those results exist, Phase 2 is prepared locally but not complete at runtime, and Phase 3 is not yet safe to build against the cloud database.

For the Appsmith page order, Supabase API query headers, login/session spike, and RTL canary, follow [PHASE3_APPSMITH_BUILD_GUIDE.md](PHASE3_APPSMITH_BUILD_GUIDE.md). Appsmith is built in its editor; the GitHub repository itself is not an Appsmith application export.

## 9. Official references

- [GitHub: Add locally hosted code to GitHub](https://docs.github.com/en/migrations/importing-source-code/using-the-command-line-to-import-source-code/adding-locally-hosted-code-to-github)
- [GitHub: Actions repository secrets](https://docs.github.com/en/actions/how-tos/write-workflows/choose-what-workflows-do/use-secrets)
- [Supabase: Personal Access Tokens and scopes](https://supabase.com/docs/guides/platform/personal-access-tokens)
- [Supabase: Database migrations](https://supabase.com/docs/guides/deployment/database-migrations)
- [Supabase: Database password and connection information](https://supabase.com/docs/guides/database/connecting-to-postgres)
