# NEXUS CRM — Phase 3 Appsmith Build Guide

**Status:** Phase 3 has started locally. This is the Appsmith implementation guide and query contract; no Appsmith Cloud application has been created or changed in this session. Phase 2 is not uploaded or applied, so live authentication, RLS, and page queries are still gated on Development.

## 1. Approved decisions

- The employee portal is a private Appsmith application backed by Supabase Auth and the Supabase REST API.
- Use the signed-in user's JWT and the public publishable key. Never put `service_role` or a database password in Appsmith.
- All database access must pass Supabase RLS or a narrowly scoped RPC. Hiding a button is only a usability choice.
- The Owner is the only current employee and the only general writer in V1. Manager, Agent, and Support access stays role-scoped and read-only, except for the approved Agent status RPCs when a real Agent is added after testing.
- Leads are active Requests where `request_type = inquiry` and status is `new`, `in_progress`, `waiting_for_customer`, or `waiting_for_stock`.
- Notifications are an internal, derived, read-only inbox. No external sends and no read/unread state in V1.
- Use Arabic and English labels. Full mirrored RTL behavior must pass the Appsmith workspace canary in section 4 before the nine-page UI is considered ready.
- Use synthetic demonstration records only.

## 2. Architecture

```mermaid
flowchart LR
  E[Employee] --> A[Private Appsmith portal]
  A -->|Email/password| S[Supabase Auth]
  S -->|Access JWT| A
  A -->|Publishable key + employee JWT| P[Supabase REST API]
  P --> R[RLS and role-checked RPCs]
  R --> D[(PostgreSQL)]
  C[Chatwoot / n8n] -. separate integration phase .-> D
```

The app uses one shared REST API configuration for the Supabase project URL, but adds the dynamic `apikey` and `Authorization: Bearer <user JWT>` headers to each API query. Appsmith's current documentation says dynamic bindings belong in query headers rather than saved datasource connection fields. The token is never saved as a shared datasource credential.

Chatwoot and n8n remain separate from the employee portal. Phase 3 reads the CRM state from Supabase; it does not edit those integrations or send customer messages.

## 3. Phase 3 stages

### Stage 3.0 — Development Auth and direction canary

Do this only after the user applies the Phase 2 migrations to the confirmed Supabase Development project and links the synthetic Owner Auth account.

1. In the user's private `nxuse` Appsmith workspace, create a Development-only app or use a clearly named NEXUS Development app. Do not point this app at Production.
2. Add a temporary login page using `docs/APPSMITH_AUTH_SPIKE.md`.
3. Use the Supabase project URL and publishable key. Ask the employee for email/password at runtime; do not save credentials in a query, widget, or app export.
4. After sign-in, query the active employee profile with the Auth response's user ID:

   ```http
   GET /rest/v1/employees?select=id,display_name,role&auth_user_id=eq.<auth-user-id>&is_active=eq.true
   ```

   Expect exactly one profile. Do not call the revoked `current_employee_id()` helper from the browser.

5. Store `access_token`, `refresh_token`, `expires_at`, `employee_id`, and `role` in one Appsmith session value with `storeValue("nexusSession", value, false)`. Appsmith documents that `persist=false` clears the session value on refresh/close. Refresh the page to confirm re-login is required.
6. Put one Arabic/English test label, input, table, and navigation item on the canary page. Check whether the workspace exposes RTL direction controls for the needed widgets and whether the whole shell mirrors correctly. Record what actually works in this Free workspace. Do not infer full RTL support from right-aligned text alone.
7. Run the rest of the Auth spike acceptance checklist in `docs/APPSMITH_AUTH_SPIKE.md` only after the user is ready to test Development. It includes serialized refresh, one retry, logout, no persistent token, and an RLS-scoped read.

**Direction risk:** Appsmith's current source code shows the Input widget's “Enable RTL” property hidden behind a `license_widget_rtl_support_enabled` feature flag. The source does not establish whether the user's Free Cloud workspace includes it. Treat full RTL as unverified; if the canary fails, stop before building nine pages and agree on a free-compatible fallback rather than silently shipping an LTR-only portal.

### Stage 3.1 — Shared shell

- Create a left/right navigation area that is verified in the canary, a page title, language toggle, current employee name/role, and Logout.
- Use one language map for all labels and status text. Format dates and EGP amounts with locale-aware `Intl` formatting; keep IDs, phone numbers, and order numbers isolated as LTR text inside Arabic screens.
- Show explicit loading, empty, success, and error messages. Do not expose raw token values or full PostgREST error payloads.
- Limit ordinary Appsmith workspace members to Viewer. Only trusted builders should have editor access.

### Stage 3.2 — Core work pages

Build Customers, Requests, and My Tasks after the Auth and direction canaries pass. Keep mutations on the Owner path or the approved status RPCs.

### Stage 3.3 — Products, inventory, orders, and delivery

Build these after the core pages. Product stock changes must use `record_stock_adjustment`; order status and delivery lifecycle actions must use their approved RPCs, not direct status updates.

### Stage 3.4 — Derived inbox, reports, and commissions

Build Notifications and Reports as role-scoped read surfaces. Build Targets & Commission from the Phase 2 views/RPCs. Audit the export request before enabling Table download.

## 4. Query and page contract

Every protected REST query must include:

```http
apikey: <Supabase publishable key>
Authorization: Bearer {{appsmith.store.nexusSession.access_token}}
Accept: application/json
```

For writes, also set `Content-Type: application/json`. For an RPC, use `POST /rest/v1/rpc/<function_name>` with JSON fields matching the SQL function arguments. Never send the JWT in a URL or log it.

| Page | Main resources | V1 behavior and allowed write path |
|---|---|---|
| **My Dashboard** | `tasks`, `customer_requests`, `orders`, `order_totals`, `inventory_availability`, `v_target_achievement` | Show today's/overdue tasks, active requests, order workflow lists, product availability, and the employee's target summary where allowed. Do not show aggregate counts derived from a truncated table response. No direct writes from dashboard cards. |
| **My Tasks** | `tasks`, optional `customers`, `customer_requests`, `orders` | Table and task detail. Owner manages tasks through table policies. A future Agent changes only assigned task status through `update_assigned_task_status(p_task_id, p_new_status, p_expected_updated_at)`. No Agent assignment, title, due-date, create, or delete action. |
| **Customers** | `customers`, `customer_contacts`, `customer_addresses`, `conversations`, `activities` | Search and open customer detail; load related data with separate scoped queries if relationship grants are not confirmed. Owner creates/edits. Other roles read only within RLS scope. |
| **Requests** | `customer_requests`, `conversations`, `customers`, `activities` | List, search, and detail. Owner creates/assigns/edits. Future Agent uses only `update_assigned_request_status(p_request_id, p_new_status, p_expected_updated_at)` for permitted transitions. Leads is a saved filter: `request_type=eq.inquiry` and `status=in.(new,in_progress,waiting_for_customer,waiting_for_stock)`. |
| **Products & Inventory** | `products`, `inventory_availability`, `stock_movements` | Catalog and current on-hand/reserved/available amounts. Owner edits catalog. Stock adjustment uses `record_stock_adjustment(p_product_id, p_quantity_delta, p_reason)`. Never write directly to `stock_movements` or `stock_reservations`. No below-zero “low stock” threshold exists in the current schema; use `available <= 0` for out-of-stock until a threshold is approved. |
| **Orders & Delivery** | `orders`, `order_items`, `order_totals`, `delivery_attempts`, `delivery_agents`, `v_support_delivery`, `order_events` | Owner creates and manages the order workflow. Support reads only the restricted `v_support_delivery` projection. Keep order status transitions behind `submit_order_for_confirmation`, `confirm_order`, `advance_order_fulfillment`, `start_delivery_attempt`, `mark_delivery_failed`, `complete_delivery`, and `cancel_order`. Do not update `orders.status` directly. Set `sales_employee_id` only as Owner before customer confirmation; confirmation freezes it. |
| **Notifications** | `tasks`, `customer_requests`, `inventory_availability`, `order_events` | Build a derived read-only inbox: pending/in-progress task due by now, active inquiry/request, product with `available <= 0`, or order event from the last 7 days. Interpret “today” in `Africa/Cairo`. No persisted dismissal/read state and no external notification. Keep each item linked to its source record and let RLS decide which source rows the employee can see. |
| **Reports** | `orders`, `order_totals`, `tasks`, `customer_requests`, `inventory_availability`, commission views | Use filters and paginated tables for orders, sales base/total, task/request status, stock availability, and role-visible target/commission summaries. The current schema has no general-purpose reporting aggregate view; do not calculate company-wide KPIs from a partial client page. Add aggregate views/RPCs only after a separately reviewed migration if the demo needs them. |
| **Targets & Commission** | `commission_periods`, `sales_targets`, `commission_plans`, `commission_plan_tiers`, `employee_commission_plans`, `commission_entries`, `v_target_achievement`, `v_commission_statement`, `v_team_performance` | Owner configures through `create_commission_plan`, `set_commission_plan_tier`, `set_commission_plan_active`, `assign_employee_commission_plan`, `create_commission_period`, and `set_sales_target`; then uses `calculate_commission_period`, `approve_commission_period`, and `reverse_commission_entry`. Manager sees self/direct reports; Agent sees own statement/target; Support sees none. Call `log_commission_export_request(p_period_id, p_format)` before enabling the Table's CSV/Excel download. This logs an authorized request, not proof the file saved. |

### Shared status and role rules

- Read data from the user's JWT. Do not trust Appsmith filters or role values as a security boundary.
- Use the employee role only to show relevant actions. The database must still reject direct requests outside the role matrix.
- Owner can write V1 operational/admin data. Agent status writes remain via RPC only; Manager and Support have no write policy.
- Use the exact transition rules, tier lifecycle, and period lifecycle defined in the migrations. Do not duplicate those rules in client-only code.
- Avoid unbounded queries: search/filter by date or status, request only required fields, and paginate tables.

## 5. Manual Appsmith build sequence

The user performs these steps after Development is ready:

1. Upload the repository privately to GitHub and apply Phase 2 to the confirmed Development Supabase project using the existing deployment guide. Send any migration error with secrets redacted.
2. Confirm the Supabase migration history and role/RLS results; link the synthetic Owner Auth user to the seeded Owner profile. No real customer data is needed.
3. Sign into `nxuse.appsmith.com`. Appsmith is built in its editor; the GitHub source folder is not an Appsmith application export. Choose **Create New → Application** for a private app named **NEXUS CRM — Development**, or use an existing dedicated Development app. Do not overwrite or connect a Production app.
4. Add a REST API datasource/query using the Development project URL. Put only the public publishable key and the signed-in user's JWT in per-query headers. Do not add a service key or database credentials. Appsmith REST API queries support request headers and JSON bodies for RPC calls.
5. Build the Auth and RTL canary page; record results before adding operational pages.
6. Add the nine pages in the approved order from the page table. Build one page, bind its queries, and check Owner-visible data before moving to the next.
7. Keep all demo records synthetic; do not send any Facebook/Telegram messages from the demo.
8. Before sharing the app, make ordinary workspace users Viewers, confirm the app is private, and recheck that no privileged key appears in app settings or queries. After the Auth/RLS and RTL checks pass, use Appsmith's **Deploy** button to publish the app; do not enable public access.

## 6. Acceptance checklist — not run yet

- [ ] Owner Supabase login succeeds; the active employee profile query returns exactly one row.
- [ ] Page refresh clears volatile tokens and asks the Owner to log in again.
- [ ] Several simultaneous expired-token queries use one serialized refresh; each failed data query is retried only once.
- [ ] Invalid refresh token clears the session and returns to Login without a retry loop.
- [ ] Logout clears session and invalidates the old token; tokens do not appear in localStorage, URLs, app widgets, logs, or saved shared datasource auth.
- [ ] Arabic and English canary checks input direction, table alignment, navigation order, and mixed phone/number/email text in the actual Free workspace.
- [ ] Owner CRUD/workflow actions succeed in Development using the specified RLS/RPC paths.
- [ ] Agent, Manager, and Support direct REST/RPC attempts match the approved allow/deny matrix; UI hiding alone is not counted as a pass.
- [ ] Agent assigned-status RPC accepts only permitted transitions and rejects peer IDs, stale `updated_at`, and any unrelated write.
- [ ] Commission export creates an audit request before the user downloads CSV/Excel.
- [ ] All nine pages show clear loading, empty, and error states.

The database and Auth checks above wait until the user uploads and applies Phase 2. Do not mark Phase 2 runtime-complete or Phase 3 live until the user runs the Development checks and shares the observed results.

## 7. Documentation references

- [Appsmith `storeValue` and session state](https://docs.appsmith.com/reference/appsmith-framework/widget-actions/store-value)
- [Appsmith REST API and query headers](https://docs.appsmith.com/connect-data/reference/rest-api)
- [Appsmith Table downloads](https://docs.appsmith.com/reference/widgets/table)
- [Appsmith create/build/deploy tutorial](https://docs.appsmith.com/getting-started/tutorials/build-your-first-app)
- [Appsmith Input widget RTL property source](https://github.com/appsmithorg/appsmith/blob/release/app/client/src/widgets/InputWidgetV2/widget/index.tsx)
- [Phase 2/3 security and commission design](PHASE2_3_SECURITY_COMMISSION_DESIGN.md)
- [Supabase Auth spike](APPSMITH_AUTH_SPIKE.md)
- [Phase 2 Development deployment guide](PHASE2_DEPLOYMENT_AND_TEST_GUIDE.md)
