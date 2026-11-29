# NEXUS CRM — Approved Project Decisions

**Date:** 2026-11-28  
**Status:** Approved by the project owner. Cloud deployment and runtime verification are pending.

## Business scope

- Single-store retail grocery CRM with synthetic demo records only until real data is explicitly introduced.
- Arabic/RTL and English/LTR are required for the future employee portal.
- Version 1 covers customers, requests, products, inventory, orders, cash-on-delivery delivery, tasks, internal notifications, reports, targets, and commission.
- Leads remain a category/filter inside Requests; no separate Leads table is created.
- No customer messages are sent from the demo. Internal notifications only.

## Identity and access

- Supabase Auth identifies each employee; `employees.auth_user_id` links the Auth user to one active CRM profile.
- Appsmith workspace sign-in remains separate from Supabase Auth. Appsmith sends the user's JWT and the public publishable key to Supabase APIs.
- The database RLS and role-checked RPCs are the security boundary. No `service_role` key or database password may be stored in Appsmith or browser code.
- Full read matrix:
  - **Owner:** all operational data and all commission/target data.
  - **Manager:** self and direct reports; no other team.
  - **Agent:** own profile and assigned work; own target and commission statement.
  - **Support:** own profile and assigned operational/delivery records; no targets or commission data.
- For V1, the Owner writes operational and administrative tables. Manager and Support have no write policies. Agent writes are deferred except for the approved status RPCs.
- The first future Agent write permission is status-only for the Agent's assigned task/request. It cannot change assignments, notes, order records, employee roles, stock, targets, or commission. Allowed transitions are enforced in PostgreSQL with an `updated_at` optimistic check. No Agent account should be created until Development acceptance/denial checks pass.
- Automation events carry `actor_type='integration'`, a provider/source, and an external event reference; `actor_employee_id` is null. Automation is not attributed to the Owner or a privileged fake employee.

## Sales and commission

- Sales attribution lives in `orders.sales_employee_id`. The Owner selects it when the source Request has no assignee and may correct it only before customer confirmation. Confirmation freezes it; changes are audited.
- Commission is calculated when an order is delivered, monthly, using `Africa/Cairo` and the order line subtotal. Delivery fees are excluded; Phase 1 has no tax or discount fields.
- Commission tiers are progressive/marginal. No example rate is treated as a real business rate or inserted as a default.
- Periods move `open → calculated → approved`. Owner-only RPCs configure plans and targets, calculate, approve, reverse, and record export requests.
- Only one manual full reversal is allowed per approved sale entry. The Owner must choose a reason (calculation, plan, attribution, or duplicate error) and write an explanation. Customer returns are outside this V1 reversal process.
- Targets are monthly net-sales amounts. A Manager's team is the Manager plus direct reports; hierarchy cycles are rejected.
- Export audit records an authorized export request, not proof that the browser saved a file.

## Appsmith session handling

- Keep Supabase access and refresh tokens in volatile `storeValue(..., false)` session state only; after a page refresh, require login again.
- Serialize refresh so concurrent expired-token requests share one refresh, retry each failed request once, then clear session and require login.
- Clear session on logout. Never log or display tokens or put them in URLs. Ordinary workspace members should be Viewers; restrict builder roles.
- Tokens remain visible to the signed-in app user and pass through the Appsmith server. This is an accepted V1 risk bounded by per-user RLS; the Appsmith auth spike must be checked before building the nine pages.

## Delivery and platform boundaries

- Local artifacts are prepared for private GitHub storage; the user performs uploads and cloud actions with step-by-step guidance.
- Do not run tests until the user is ready to upload/use the Development environment. Do not claim a migration or test has run without its output.
- Apply only to a confirmed Development Supabase project. Inspect remote migration history first; never reconcile unknown SQL Editor changes by guessing.
- Do not add paid cloud resources or payment methods without explicit approval.
- Facebook and Telegram are connected to Chatwoot per the user's report. This phase does not change Chatwoot, n8n, or Appsmith cloud settings and sends no messages.

## Phase 3 page map

Build nine pages in Appsmith after Phase 2 and the Appsmith auth spike are verified:
1. Login
2. My Dashboard
3. My Tasks
4. Customers
5. Leads (view of active inquiries; no separate Leads table)
6. Requests
7. Orders
8. Notifications
9. Reports

`Products & Inventory` and `Targets & Commission` UI pages are deferred from the V1 page list to V1.1 (their database schema and RPCs remain intact).
