# NEXUS Phase 2 and Phase 3 Security, Commission, and Targets Design

**Status:** Design approved; Phase 2 SQL/configuration is prepared locally. Not yet applied to Supabase Development; database tests have not been run. Phase 3 local build preparation has started; no Appsmith Cloud application has been changed.
**Date:** 2026-11-28
**Prerequisites:** Phase 1 local migrations and synthetic seed; application to a confirmed Development Supabase project remains a separate deployment step.

## 1. Purpose and Approved Decisions

Design Supabase authentication, employee authorization, row-level access, internal notifications, the Appsmith employee portal, and a commission/targets module for the single-store retail CRM.

The user approved these decisions:

- The employee portal is private in Appsmith Cloud.
- Supabase Auth identifies each employee. Appsmith sends that employee's JWT to Supabase APIs; no `service_role` key is stored in Appsmith.
- Notifications in V1 are internal only. No customer messages are sent.
- Leads are a view/category within Requests. No separate Leads table is introduced.
- Add a ninth page, **Targets & Commission**, to the eight-page portal.
- Commission rate/value examples are not approved business rates and must not be inserted as production defaults.
- Implement all future schema changes in a new third migration. Do not edit Phase 1 migration files.
- Apply the full Owner/Manager/Agent/Support read matrix. In V1 the Owner writes operational data; the first non-Owner write path is Agent status RPCs only.
- Use `Africa/Cairo`, monthly progressive/marginal commission on delivered order line subtotal, excluding delivery fee; no taxes or discounts exist in Phase 1.
- The Owner enters one full reversal for an approved entry with a required reason; returns are not an automatic reversal trigger.
- Owner alone sets/corrects `sales_employee_id` before confirmation; the database freezes attribution after confirmation and audits changes.
- Keep both Supabase Auth tokens in volatile Appsmith session state with `storeValue(..., false)`, serialize refresh, retry once, and require sign-in again after page refresh. This client-visible token design is an accepted V1 risk; no service-role key is used in Appsmith.
- Chatwoot automation events use explicit integration provenance and a source event, with a null employee actor; never attribute automation to the Owner.

## 2. Hosting and Identity Flow

```text
Employee browser
    │ private Appsmith workspace sign-in
    ▼
Appsmith Cloud — employee UI and page-level sharing
    │ Supabase publishable key + that employee's Supabase Auth JWT
    ▼
Supabase Data API / approved RPCs — RLS and authorization
    ▼
Supabase PostgreSQL — CRM, commission, targets, audit history
```

- Appsmith hosts and runs the portal. Supabase hosts authentication and data. GitHub stores the reviewed database migrations and an export/backup of the Appsmith app; it is not the runtime host for either service.
- Appsmith workspace membership controls who can open the private portal. Supabase Auth and RLS independently control which records and functions that user can access. The approved design uses both sign-ins; no SSO is assumed.
- Appsmith calls Supabase through REST/Data API queries using the public publishable key and the signed-in employee's JWT. The JWT maps the request to Supabase's `authenticated` role, allowing Postgres policies to use `auth.uid()`.
- Appsmith's workspace login is separate from Supabase Auth. A V1 sign-in helper can call Supabase Auth's password and refresh-token endpoints, then keep access/refresh tokens in Appsmith session state (`storeValue(..., false)`) and pass the access token in each REST query's dynamic `Authorization` header. Dynamic bindings belong on individual REST queries; Appsmith's Authenticated API datasource configuration does not evaluate them.
- Session state is still browser/client-visible and is not a secret vault. Appsmith warns against storing sensitive values persistently with `storeValue()`. Never persist refresh tokens across browser sessions; clear session state on logout and verify expiry/refresh in a small synthetic-user prototype before building the portal. If client-visible user tokens are unacceptable, stop and choose a server-side session/BFF or a different frontend before Phase 3.
- Do not use a shared privileged PostgreSQL account or Supabase secret/service-role key from Appsmith. Supabase documents that secret/service-role keys bypass RLS; browser-facing requests should use the publishable key with a user JWT and correctly configured RLS.
- Any `SECURITY DEFINER` function must validate the authenticated employee and role inside the function because it executes with elevated privileges.
- Database views exposed through the Data API use `security_invoker = true`, so the caller's permissions and underlying table RLS apply.

### 2.1 Current free-plan feasibility — checked 2026-11-28

- Appsmith Cloud Free currently lists up to five workspace users. The previously stated V1 scope of one employee fits that limit, including a small number of builder/test accounts. The account dashboard remains the source of truth for the user's current plan.
- Supabase Free currently includes 500,000 Edge Function invocations per month and two active projects, but projects with low activity can be paused after a week. This is suitable for a demo/pilot within quotas, not an uptime guarantee.
- n8n Cloud has a 14-day trial, not an ongoing free Cloud plan. The current trial advertises 1,000 executions; after the trial the instance stops and is eventually deleted unless upgraded. The Community edition is free when self-hosted, but still needs a continuously available host and operational maintenance.
- Chatwoot Cloud changed its API/webhook access in July 2026: new Free accounts do not receive API/webhook access, and existing Free accounts were given a two-week transition. Connecting Facebook and Telegram inboxes does not prove CRM webhook/API access is available. Confirm the actual account plan and whether Settings → Integrations → Webhooks is usable before committing to automatic sync.
- Therefore, the four services can be connected technically, but the current Chatwoot and n8n Cloud Free/trial plans do not guarantee a permanently free automated integration. No subscription or cloud resource has been changed.

## 3. Phase 2 — Authentication and Authorization

### 3.1 Supabase Auth setup

- Disable public sign-ups for the internal CRM. Provision each employee account through the Supabase Dashboard or a trusted admin flow.
- Link each `auth.users.id` to exactly one active `employees.auth_user_id` profile. The seeded demo Owner is not an Auth account and has no password; Phase 2 links or replaces it in Development.
- The first live account is the Owner. Future roles remain available for Agents, Managers, and Support; do not create staff accounts until needed.
- Keep Appsmith's workspace role separate from the CRM role. Appsmith Viewer/Developer permissions do not replace Supabase RLS.

### 3.2 Role vocabulary and scope

Map CRM roles to existing values: `owner`, `sales_manager`, `sales_agent`, and `support_agent`.

| Role | Commission and targets access | Proposed team scope |
|---|---|---|
| Owner | All plans, assignments, targets, periods, statements, and team performance; may configure and approve | All employees |
| Manager | Own records plus the manager's direct reports | Direct reports, represented by `employees.manager_employee_id`; no separate teams table in V1 |
| Agent | Own plan assignment, target, statement, and achievement only | The authenticated employee only |
| Support | No access to commission, target, or compensation views | Operational CRM access is defined separately and is not implied to be zero |

For this module, direct table writes are denied to browser roles. Owner-only RPCs manage plans, tiers, assignments, targets, calculation, and approval. Manager and Agent access is read-only unless a later approved requirement says otherwise.

### 3.3 Approved core CRM access matrix

| Data area | Owner | Manager | Agent | Support |
|---|---|---|---|---|
| Employee profiles | All; manage roles and active status | Self and direct reports | Own profile | Own profile |
| Customers, contacts, addresses | All | Customers linked to own/direct-report work | Customers linked to work assigned to the Agent | Customers linked to assigned support work |
| Conversations and requests | All | Own/direct-report assignments | Assigned requests/conversations | Assigned requests/conversations |
| Orders and delivery records | All | Orders attributed/assigned to self or direct reports | Own attributed orders and orders linked to assigned requests | Linked order status and delivery coordination only |
| Products and stock | Manage catalog and adjustments | Read | Read catalog and availability | Read catalog and availability; no global stock ledger |
| Tasks and activities | All | Self/direct-report work | Assigned work | Assigned work |
| Audit history | All | No raw audit table; only approved operational views | No raw audit table | No raw audit table |
| Targets and commissions | All | Self and direct reports | Own only | None |

Assignment scope is enforced in Postgres. The `orders`, `order_items`, and `delivery_attempts` tables use column-level SELECT grants as well as RLS; `v_support_delivery` is a `security_invoker` view over rows assigned through a Support request. No staff role receives commission data unless the role-specific compensation policy allows it. Operational table writes are Owner-only; the narrow Agent status RPCs are defined in the next migration.

### 3.4 RLS approach

- RLS policies and PostgreSQL grants are both required. Revoke unnecessary `anon`/`authenticated` table privileges, then grant only the operations each role needs; a row policy does not remove a broad table grant.
- RLS is enabled on all Phase 1 tables and the six commission tables; grants are explicit and paired with role-aware policies.
- Use narrowly scoped helper functions to resolve the authenticated employee and determine Owner, self, or direct-report scope without recursive RLS queries.
- Expose no commission rows to `anon`. Support gets no commission/targets rows. Managers do not see unrelated teams. Agents do not see peers.
- The role matrix above applies to both the **commission and targets module** and the core CRM read scopes.
- Use `security_invoker = true` on `v_target_achievement`, `v_commission_statement`, and `v_team_performance`.
- If Support gets a restricted delivery view, it must be `security_invoker`, have the minimum required base-table/column `SELECT` grants, and have an RLS policy that admits only linked assigned work. A security-invoker view with no matching grants or policy will correctly return an error or no rows; test both allowed and denied Support identities.
- `employees.manager_employee_id` rejects self-management and reporting cycles. A transaction advisory lock makes the cycle check serialize concurrent hierarchy changes.

## 4. Phase 3 — Proposed Appsmith Page Map

Build the portal in the private `nxuse` Appsmith workspace, with Arabic/RTL and English/LTR behavior.

1. **My Dashboard** — assigned work, order status, low-stock indicators, and role-scoped performance summaries.
2. **My Tasks** — tasks and follow-up actions visible to the employee's role.
3. **Customers** — customer profiles and related allowed history.
4. **Requests** — inquiries and purchase requests, with Leads as a saved filter/view over `customer_requests`; no separate Leads table or page.
5. **Products & Inventory** — catalog, on-hand/reserved/available quantities, and reasoned stock adjustments.
6. **Orders & Delivery** — order approval, product selection from the catalog, picking, packing, dispatch, delivery attempts, COD collection, and failed-delivery disposition.
7. **Notifications** — internal notices derived from requests, tasks, low stock, and order events; no external sends and no separate notifications table in this design.
8. **Reports** — role-scoped operational summaries.
9. **Targets & Commission** — targets, period status, statement, team view for Managers, and audited CSV/Excel download.

Appsmith must not decide access by hiding widgets. The same operation must be rejected by RLS or a server-side RPC when called directly.

This preserves eight operational pages plus the ninth commission page. It follows the reviewed recommendation to keep Leads as a filter within Requests and give Products & Inventory its own page. Stock adjustment actions remain separately permission-checked in Postgres.

## 5. Commission and Targets Data Model — Approved

The third migration is `supabase/migrations/20261127000200_phase2_security_commission.sql`; the fourth is `supabase/migrations/20261127000300_agent_status_rpcs.sql`. Both are additive and leave the two Phase 1 migration files unchanged. They are prepared locally but have not yet been applied to Development.

### 5.1 Required tables

| Table | Proposed responsibility |
|---|---|
| `commission_plans` | Named, active/inactive commission plan and currency. No example rate is treated as a business default. |
| `commission_plan_tiers` | Non-overlapping sales thresholds and percentage rates belonging to a plan. Monetary thresholds use `numeric(12,2)`; rate precision is proposed as `numeric(7,4)`. |
| `employee_commission_plans` | Employee-to-plan assignment with effective dates; prevent overlapping active plan assignments for the same employee. |
| `commission_periods` | One monthly period, currency/time-zone snapshot, status, calculation metadata, and approval metadata. |
| `sales_targets` | One monetary sales target per employee and commission period, using `numeric(12,2)`. Team achievement is aggregated from employee targets. |
| `commission_entries` | Per-order commission or reversal with employee, period, order, plan, amount/base/rate/currency snapshots, optional tier-slice snapshot for progressive rates, and a reference to a reversed entry when applicable. Money fields use `numeric(12,2)`. |

### 5.2 Required data constraints

- Use `numeric(12,2)` for every stored commission amount, target, sales base, threshold, and monetary snapshot; keep commission rates in a separate fixed-precision percentage field such as `numeric(7,4)`.
- Use progressive/marginal tiers. Keep one commission entry per order/employee/entry type and store applied tier slices in `tier_snapshot`; `rate_snapshot_percent` is the weighted effective rate for that order.
- Require `UNIQUE (order_id, employee_id, entry_type)` on `commission_entries`, with `entry_type` limited to `sale` or `reversal`; make order and employee references non-null.
- Commission rows must have a positive amount, non-negative sales base, a rate snapshot, plan snapshot/reference, and no reversal reference. Reversal rows must have a negative amount and a non-null `reversal_of_entry_id` referencing an original commission row.
- Enforce one full reversal per original (`UNIQUE (reversal_of_entry_id)`), matching order and employee, and equal absolute value to the original amount. Check this in a restricted RPC/trigger under row locks; a plain row `CHECK` cannot compare against another row.
- A reversal is posted to a new open commission period and never edits the approved source period or source entry. No partial reversals in V1.
- Tier ranges must be valid and non-overlapping within a plan. Once a plan is assigned, its tiers are immutable; create a new plan version for future rates. An employee cannot receive overlapping effective-date assignments.
- Period end must be after period start; periods cannot overlap; targets cannot be negative and must be unique by employee/period/metric. A period has one monthly net-sales target metric in V1.
- Rate/base/currency/plan snapshots on entries are immutable after calculation; all entries and period totals become immutable after approval. Approved data changes are represented by a reversal in a later open period.

### 5.3 Phase 2 policies and narrow schema additions

- The Phase 2 commission migration defines the approved grants and RLS policies for Phase 1 core tables, which had RLS enabled but no employee policies. Both prior migrations remain unchanged.

- Add `orders.sales_employee_id` as the explicit employee credited for a sale; freeze it when the order is customer-confirmed. The Phase 1 `created_by_employee_id` and `confirmed_by_employee_id` identify workflow actors and do not reliably identify the salesperson when the business grows.
- Only the Owner may set/change `sales_employee_id` before customer confirmation in V1. Every change is audited with old/new employee IDs in safe audit metadata; after confirmation the attribution is immutable. A later role delegation requires an explicit decision.
- Add `employees.manager_employee_id` as a self-reference to represent direct reports for Manager scope. Reject self-reference and recursive reporting cycles in a race-safe database guard; this avoids an additional team table in V1.
- Extend `audit_events` with an explicit actor type/source event and safe metadata, allow an `export` operation, and record an authorized export request without storing exported row contents. Automation events must use `actor_type='integration'`, a source provider and source event ID, with `actor_employee_id=NULL`.

### 5.4 Calculation and period lifecycle

Proposed period state: `open → calculated → approved`. The Owner may calculate and approve; Manager reads team results, while Agent reads own results. No role can edit commission entries after approval.

`calculate_commission_period(period_id)` will:

1. Require an authenticated active Owner **inside the function**.
2. Lock the period row for the duration of calculation and reject an approved period.
3. Select delivered orders whose successful `delivery_attempts.delivered_at` falls within the period in the configured store timezone; the order's current status must be `delivered`.
4. Use order line subtotal as the commission base. Phase 1 has no tax or discount columns; shipping is represented by `delivery_fee` and is excluded by the proposed rule.
5. Attribute each order to its explicit `sales_employee_id`, select the employee's effective plan, and apply the approved tier method in stable delivery-time/order-ID order. Store immutable base/amount/effective-rate snapshots and the per-tier slices if progressive tiers are selected.
6. Insert the period's entries and mark it calculated in one transaction. A repeated call for a calculated period returns the existing sale-entry count without writing duplicates. If any part fails, the transaction rolls back.
7. Reject recalculation after approval.

`approve_commission_period(period_id)` is an Owner-only RPC. Approval freezes the period and its entries. An immutability trigger rejects entry changes and any period change after approval.

### 5.5 Reversals

Proposed minimal V1 behavior: a reversal is a manual correction entered by the Owner through a restricted RPC, with a mandatory reason code and explanation. It is a negative entry that references one previously approved positive commission entry, copies its employee/order/rate snapshot, and equals the original amount. Allowed V1 reasons should be limited to recorded calculation, plan, attribution errors, or a duplicate entry. It does not automatically represent a customer return, because returns and partial refunds are outside V1. The reversal is posted to a later open period; it never edits the approved source period.

### 5.6 Views and exports

- `v_target_achievement`: target amount, delivered net sales, remaining amount, and achievement percentage by employee and period.
- `v_commission_statement`: an employee's commission and reversal entries with the saved plan/rate/base snapshots.
- `v_team_performance`: team-level targets, achieved sales, achievement rate, and commission totals; Manager sees own direct reports, Owner sees all.
- Appsmith's Table download supports CSV/Excel. The export button will call a role-checked audit RPC before enabling/download of the RLS-filtered rows. The audit event records an authorized export request, employee, period, format, and safe filters; it does not claim that the browser successfully saved the file.

### 5.7 Audit behavior

- Attach the existing append-only audit trigger to the six new commission tables; do not store before/after personal data or secrets.
- Audit period calculation, approval, reversal, and export through restricted functions, recording actor, period/entity, and safe metadata.
- Approved-period immutability is enforced in the database, not only in Appsmith controls.

## 6. Security Test Plan — Prepared, Not Run

The user asked not to run tests yet because PostgreSQL is not installed locally. The SQL test files and a manual GitHub Actions test workflow are prepared; no test has been executed. Run tests only after the migration is uploaded and the dedicated Development target is confirmed.

| Case | Expected result |
|---|---|
| Anonymous/`anon` request reads commission tables, views, or calls protected RPCs | No rows and/or permission denial; no commission data returned |
| Agent A reads own plan, target, period, statement, and achievement | Only Agent A's rows are visible |
| Agent A requests Agent B's rows through a table, view, REST filter, or export RPC | No rows or permission denial |
| Manager reads own and direct-report performance | Own/direct-report rows only; another manager's team is invisible |
| Assign a manager to self, create a two-person/indirect reporting cycle, or race two conflicting assignments | Rejected; hierarchy remains acyclic |
| Owner reads all commission records | All rows are visible; configuration/calculation/approval RPCs succeed |
| Support reads commission tables/views and restricted delivery view | No commission/targets rows; only assigned, approved delivery fields if base grants and matching RLS permit them |
| Agent/Manager calls Owner-only calculation, approval, reversal, or configuration RPC directly | Permission denied even if the Appsmith button is invoked manually or hidden |
| Recalculate the same open period twice | Same entries/totals; no duplicates under the required unique key |
| Attempt overlapping tiers or employee plan assignments | Rejected by database constraint/trigger |
| Attempt positive/overlarge/duplicate reversal | Rejected; one full reversal cannot exceed its referenced commission |
| Create reversal without mandatory reason, or by a non-Owner | Denied; only Owner correction with an allowed reason is recorded |
| Change `sales_employee_id` as Agent/Manager or after order confirmation | Denied; Owner changes before confirmation produce an audit event |
| Update/delete an approved period or its entries | Rejected by database immutability trigger |
| Read `security_invoker` views as Agent/Manager | Results match the same caller's base-table RLS scope |
| Authorized export | RLS-filtered statement only and an audit event with actor, period, and format |
| Unauthorized export or forged employee ID | Denied; no event falsely attributes the action to another employee |
| Search Appsmith app configuration/export for service-role credentials | None present |

## 7. Implementation Status and Phase 3 Gate

Approved design decisions are recorded in `PROJECT_DECISIONS.md`. Phase 2 files are prepared locally and are not yet deployed:

- `20261127000200_phase2_security_commission.sql` adds employee scopes, role-aware RLS/grants, audit provenance, the commission/targets ledger and RPCs, and security-invoker views.
- `20261127000300_agent_status_rpcs.sql` adds only the approved Agent task/request status RPCs.
- `supabase/tests/` contains pgTAP cases; `.github/workflows/supabase-database-tests.yml` is manual-dispatch only. No tests have run.
- `.github/workflows/supabase-development-deploy.yml` defaults to a dry-run and requires typing the Development project reference before apply.
- `docs/PHASE2_DEPLOYMENT_AND_TEST_GUIDE.md` explains the private GitHub upload, Development migration, Auth Owner linkage, and later verification.
- `docs/APPSMITH_AUTH_SPIKE.md` is the required pre-page sign-in/session prototype worksheet. No Appsmith application has been created or tested.

Phase 2 files are prepared locally but not uploaded or applied. Runtime Phase 2 is complete only after the migration history, schema, RLS/Auth checks, and the Appsmith sign-in spike succeed on Development. Phase 3 local preparation has started in `docs/PHASE3_APPSMITH_BUILD_GUIDE.md`; build and connect the live Appsmith pages after that evidence is available. Appsmith is the portal host, and Supabase remains the Auth/database host.

## 8. Official Documentation Consulted

- [Step-by-step platform connection guide](PLATFORM_INTEGRATION_GUIDE.md)
- [Supabase API keys and RLS roles](https://supabase.com/docs/guides/getting-started/api-keys)
- [Supabase Row Level Security](https://supabase.com/docs/guides/database/postgres/row-level-security)
- [Supabase views and `security_invoker`](https://supabase.com/docs/guides/database/views)
- [Appsmith Table widget downloads](https://docs.appsmith.com/reference/widgets/table)
- [Appsmith pricing and free user limit](https://www.appsmith.com/pricing)
- [Appsmith session storage](https://docs.appsmith.com/reference/appsmith-framework/widget-actions/store-value)
- [Appsmith security guidance](https://docs.appsmith.com/product/security)
- [Chatwoot Cloud API/webhook plan change](https://www.chatwoot.com/blog/updating-api-and-webhook-access-on-chatwoot-cloud)
- [Chatwoot webhook signatures and event setup](https://app.chatwoot.com/hc/user-guide/articles/1677693021-how-to-use-webhooks)
- [n8n Cloud trial terms](https://support.n8n.io/article/how-do-i-cancel-my-trial)
- [Supabase Edge Function limits](https://supabase.com/docs/guides/functions/limits)
- [Supabase Free project pausing](https://supabase.com/docs/guides/platform/free-project-pausing)
