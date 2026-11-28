# Demo Data Plan — NEXUS Retail CRM V1

## Scope

- No real business/customer records are available for import.
- Seed data is synthetic and is loaded only after the initial schema migration.
- The seed includes one Owner employee profile without a Supabase Auth user or password. Phase 2 links it to the user account created in Supabase Auth.
- Use a development/demo Supabase project. Never send seed messages to actual Facebook or Telegram conversations.
- The seed is idempotent and uses stable demo UUIDs so it can be reapplied without duplicating records.

## Demo Dataset

The SQL seed creates:

- One synthetic Owner employee profile and one store delivery agent.
- Four synthetic customers with example.test email addresses and clearly fictional addresses.
- Six demo products across piece, pack, and kilogram units.
- Opening stock movements with synthetic quantities.
- Three customer requests and three local demo conversations. Demo conversations are marked with provider=demo and use no real Chatwoot IDs.
- Three orders: one awaiting customer confirmation, one confirmed with active reservations, and one delivered with a completed delivery attempt and recorded cash collection.
- Order lines, order events, stock reservations, activity notes, follow-up tasks, and one processed synthetic integration event.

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
- To clear demo records, use a reviewed development-only cleanup procedure after all related demo rows are confirmed. Do not run blanket deletes against production.

## Acceptance Checks

- Customer, request, order, item, stock, and delivery references resolve consistently.
- The delivered order has matching negative stock movements and collected amount.
- The confirmed order has active reservations and remains within available stock.
- The awaiting-confirmation order has no reservation.
- Reapplying the seed creates no duplicate records.
- No real personal information or secrets appear in the seed.
