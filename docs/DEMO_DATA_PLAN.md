# Demo Data Plan — NEXUS Retail CRM V1

## Scope

- No real business/customer records are available for import.
- Seed data is synthetic and is loaded only after all required migrations in a Development/demo project.
- The seed includes one Owner employee profile without a Supabase Auth user or password. Phase 2 links it to the user account created in Supabase Auth.
- Use a development/demo Supabase project. Never send seed messages to actual Facebook or Telegram conversations.
- The seed is idempotent and uses stable demo UUIDs so it can be reapplied without duplicating records.

## Seed order

1. Apply all four files in `supabase/migrations/`.
2. Run `supabase/seed/phase1_demo.sql` once for the core CRM records.
3. Create and link the synthetic Owner Auth user using the Phase 2 deployment guide.
4. Run `supabase/seed/phase2_demo.sql` for the active inquiry and commission setup.

`supabase/config.toml` keeps automatic seeding disabled. Run these files manually in the confirmed Development project's SQL Editor; do not run them against production.

## Demo Dataset

The SQL seed creates:

- One synthetic Owner employee profile and one store delivery agent.
- Four synthetic customers with example.test email addresses and clearly fictional addresses.
- Six demo products across piece, pack, and kilogram units.
- Opening stock movements with synthetic quantities.
- Three core customer requests and three local demo conversations from the Phase 1 seed, plus one active inquiry and synthetic Facebook conversation from the Phase 2 seed. Demo conversations use provider=demo and contain no real Chatwoot IDs.
- Three orders: one awaiting customer confirmation, one confirmed with active reservations, and one delivered with a completed delivery attempt and recorded cash collection.
- Order lines, order events, stock reservations, activity notes, follow-up tasks, and one processed synthetic integration event.
- One progressive EGP commission plan with two example tiers (2% up to EGP 100, then 3% on the amount above EGP 100), assigned to the Demo Owner for November 2026.
- One open November 2026 commission period and a synthetic EGP 100 net-sales target. The delivered Phase 1 demo order has EGP 110 in items, so target achievement is 110%.

The Phase 2 seed does not insert commission ledger entries or approve the period. After the Owner Auth link and Appsmith login work, the Owner calculates the period through `calculate_commission_period`; the expected example commission is EGP 2.30. This exercises the same role-checked RPC used by the app.

## Demo Currency and Pricing

- The store country is intentionally unset until the business location is confirmed.
- Seed prices use EGP as a visible placeholder based on the user's locale. All values are synthetic and must be replaced with the store's real currency/prices before production use.
- V1 stores final customer-approved prices and does not calculate tax or discounts.

## Safety Rules

- Names, addresses, contacts, and events are fictional.
- Email addresses use the reserved example.test domain. No real phone numbers or real social account IDs are included.
- No passwords, access tokens, API keys, or provider secrets are stored in seed files.
- Demo data does not trigger outbound messages or connect to live channels.
- The seed is for a demo/development database only; never use it to reset or overwrite production data.
- The Phase 2 seed stops unless the store is in demo mode with EGP and `Africa/Cairo`, and the expected synthetic Owner, customer, and delivered order exist.
- To clear demo records, use a reviewed development-only cleanup procedure after all related demo rows are confirmed. Do not run blanket deletes against production.

## Acceptance Checks

- Customer, request, order, item, stock, and delivery references resolve consistently.
- The delivered order has matching negative stock movements and collected amount.
- The confirmed order has active reservations and remains within available stock.
- The awaiting-confirmation order has no reservation.
- Reapplying the seed creates no duplicate records.
- The active inquiry appears in the Leads filter; the target view shows EGP 110 achieved against EGP 100.
- After the Owner calculates the open period, the commission statement shows one EGP 2.30 sale entry.
- No real personal information or secrets appear in the seed.
