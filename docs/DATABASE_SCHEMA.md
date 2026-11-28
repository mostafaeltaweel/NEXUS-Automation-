# Database Schema — NEXUS Retail CRM V1

**Status:** Phase 1 schema baseline  
**Database:** Supabase PostgreSQL  
**Migrations:** supabase/migrations/20261127000000_phase1_core_schema.sql and supabase/migrations/20261127000100_phase1_business_rules.sql  
**Demo seed:** supabase/seed/phase1_demo.sql

## 1. Design Defaults

- One store is represented by one row in store_settings. Country is nullable until confirmed. The demo seed uses EGP as a replaceable placeholder only.
- Monetary amounts use numeric(14,2). Quantity uses numeric(14,3), allowing both piece and weight-based products. V1 does not calculate tax or discounts.
- Product prices use the configured single-store currency. New orders copy that currency; each order snapshots currency, delivery fee, address, product name, unit, quantity, and unit price.
- Orders use cash on delivery. Store delivery agents are records without login accounts.
- Orders are not partially fulfilled. A confirmed order’s lines are immutable; a change requires cancellation and a replacement order.
- Customer matching uses external channel identifiers and normalized contacts. The database does not automatically merge customers.
- Use timestamptz in UTC. The application may display times in the store’s configured timezone.
- UUID primary keys are generated in PostgreSQL. Business records are archived or deactivated rather than hard-deleted.

## 2. Tables

| Table | Purpose and important columns |
|---|---|
| store_settings | Single-store configuration: name, nullable country code, ISO-style three-letter currency, timezone, demo flag. The migration seeds one singleton row. |
| employees | Employee profile, optional link to Supabase Auth user, display name, role, active flag. The demo seed creates one Owner profile without a password or Auth account. |
| customers | Customer display name, notes, created/updated timestamps, archive timestamp. Display-name lookup is indexed. |
| customer_contacts | Customer phone/email/social identifiers; channel, original value, normalized value, external contact ID, verification and primary flags. External IDs are unique within a channel when present. |
| customer_addresses | Reusable delivery addresses with recipient, contact phone, address line, area, city, postal code, instructions, and one default address per customer. |
| conversations | Customer, channel, provider, external account/inbox/conversation identifiers, status, and last message time. Message bodies are not copied into this table. |
| customer_requests | Inquiry or purchase intent, customer, optional conversation, status, summary, notes, and assigned employee. No B2B lead table is included. |
| products | SKU/barcode, name, category, unit code, current price, active/archive state. SKU and barcode are unique when present. |
| orders | Customer, optional unique originating request, order number, lifecycle status, currency snapshot, COD method, optional delivery fee, delivery-address snapshot, customer approval evidence, cancellation details, and inspected-goods outcome for a cancelled failed delivery. |
| order_items | Immutable-after-confirmation product snapshot, unit snapshot, positive quantity, nonnegative unit price, generated line total. Each product appears at most once per order. |
| stock_movements | Append-only physical stock ledger: opening, adjustment, delivery, damage, or loss; signed quantity delta, reason, optional order, actor, timestamp. A separate returns workflow is outside V1. |
| stock_reservations | One row per order item; product, quantity, active/released/consumed status, actor and resolution time. A database trigger prevents reservations from exceeding stock. |
| delivery_agents | Store delivery agent name, optional contact number, and active flag. |
| delivery_attempts | Attempt number, order, agent, dispatch/delivery/failure times, outcome, failure reason, and COD amount collected. Retry creates a new attempt. |
| tasks | Manual follow-up work optionally linked to a customer, request, or order; status, priority, assignee, due/completed time. |
| activities | Employee-entered customer/order/request timeline notes and interaction summaries. No message content is synchronized automatically. |
| order_events | Append-only order status and confirmation history with actor, from/to status, event time, and sanitized metadata. |
| audit_events | Append-only database audit metadata: table/entity, entity ID, operation, changed field names, actor, correlation ID, timestamp. It intentionally omits before/after PII values. |
| integration_events | Provider event ID, event type/direction, payload hash, processing state, attempt count and sanitized metadata. A unique provider/account/event key prevents duplicate event records. |

## 3. Enumerations and State Values

- Employee roles: owner, sales_manager, sales_agent, support_agent. Only Owner is seeded and used in V1.
- Customer request types: inquiry, purchase. Statuses: new, in_progress, waiting_for_customer, waiting_for_stock, resolved, converted_to_order, cancelled.
- Product units: piece, kg, g, l, ml, pack, box, other.
- Order statuses: draft, awaiting_customer_confirmation, confirmed, picking, packed, ready_for_delivery, out_for_delivery, delivery_failed, delivered, cancelled.
- Delivery attempt statuses: out_for_delivery, failed, delivered.
- Task statuses: pending, in_progress, completed, cancelled. Priorities: low, normal, high.
- Stock movement types: opening, adjustment, delivery, damage, loss. Returned goods from a failed delivery remain under reservation until the employee records a disposition at cancellation.
- Reservation statuses: active, released, consumed.
- Integration event states: received, processing, processed, failed, ignored.

## 4. Relationships and Integrity Constraints

- Order customer and order-line product references are required and use restrictive deletion.
- An order request reference is optional and unique, so one request cannot create multiple V1 orders; when present, the request and order must belong to the same customer.
- Confirmed and later order states require a customer approval timestamp, confirmation timestamp, delivery address, and at least one order item.
- Order-line quantity must be greater than zero. Price and delivery fee cannot be negative.
- A confirmed order line must have an active reservation equal to its ordered quantity.
- Active reservations for any product cannot exceed the physical stock ledger balance.
- Physical stock cannot fall below active reservations or below zero.
- Order status transitions are checked by a trigger; delivered and cancelled are terminal states.
- Each order can have one active delivery attempt; retries preserve previous failed attempts.
- Cancelling after a failed delivery requires and stores whether the goods returned sellable, returned damaged, or were lost.
- External integration event IDs are unique by provider and account.
- A default customer address is unique per customer.
- Foreign-key, status, quantity, money, and nonempty-text checks are defined in the migration.

## 5. Indexes

The migration creates indexes for:

- Customer name and contact lookup; contact channel/external ID.
- Customer addresses, conversations, requests by customer/status/assignee.
- Active products by category and normalized SKU/barcode.
- Orders by customer, status, request, and newest creation time.
- Order items by order and product.
- Stock movements and reservations by product and time/status.
- Delivery attempts by order/status and active attempt uniqueness.
- Tasks by status/due time/assignee and activities by customer/time.
- Order events and audit events by entity and time.
- Integration event idempotency and processing status.

## 6. Transactional Database Operations

Use the database RPC functions for operations that must be atomic:

- confirm_order: records employee-entered customer approval, checks all line availability under product row locks, inserts reservations, then confirms the order in one transaction.
- advance_order_fulfillment: permits only the ordered Picking → Packed → Ready for Delivery transitions.
- start_delivery_attempt: creates one active dispatch attempt and moves the order to Out for Delivery.
- mark_delivery_failed: records the failure while retaining reservations for a possible retry.
- complete_delivery: consumes active reservations, posts negative delivery stock movements, records the cash collected and marks the order delivered in one transaction.
- cancel_order: cancels eligible orders and releases reservations; a failed delivery requires the employee to record whether goods returned sellable, returned damaged, or were lost. Damaged/lost quantities create stock write-off movements.
- record_stock_adjustment: records a reasoned manual stock movement without reducing stock below active reservations.

All RPCs require an active authenticated Owner employee. Execute grants are restricted to the authenticated role; public and anonymous callers are denied. The functions do not send messages or call external services.

## 7. Audit, Events, and Access Boundary

- Row triggers write operation, actor, entity, and changed field names to audit_events. They do not store raw contact values or message bodies.
- Order status changes write order_events with from/to states. Business activity notes remain in activities.
- integration_events stores external IDs and hashes, not raw message payloads. Do not place tokens, message bodies, or customer secrets in metadata.
- Row Level Security is enabled on all public data tables. No direct user policies are added in Phase 1; Phase 2 will define and review Owner access. Security-definer RPCs perform explicit active-Owner checks.
- Supabase Auth user creation and employee linking are manual Phase 2 setup; seed data never contains a password or auth secret.

## 8. Known Deployment Preconditions

- The current audit has no Supabase project reference or schema export. Apply this initial migration only to a confirmed empty development project, or after comparing it with a non-secret schema-only export.
- Do not apply this file to an unidentified or production project. The migration is checked into the repository before any cloud application.
- No local PostgreSQL/Supabase runtime is installed, per the cloud-first constraint. Migration syntax and cross-file references receive static review here; cloud execution remains a deployment verification step.
- The demo seed uses synthetic addresses and example.test emails. EGP is only a demo placeholder and must be replaced before real sales if the store’s currency differs.
