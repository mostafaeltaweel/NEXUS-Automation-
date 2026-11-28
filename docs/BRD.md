# Business Requirements Document — NEXUS Retail CRM V1

**Status:** Business requirements baseline approved by the user on 2026-11-27; the Phase 1 database design package is prepared locally and awaits Development-project verification before deployment.  
**Version:** 0.2 (English)  
**Date:** 2026-11-27

## 1. Purpose

NEXUS helps one retail supermarket organize customers and incoming orders, check products and stock manually, prepare orders, and deliver them through the store’s own delivery agent. V1 uses synthetic demo data and one system user.

## 2. Business Context and Boundaries

- Approved business model: direct-to-consumer supermarket retail with delivery.
- Initial operation: one store and one NEXUS user.
- Products and stock are managed inside NEXUS, with manual stock updates.
- Payment method: cash on delivery only.
- Delivery: a store-employed delivery agent.
- Order quantities are reserved when the customer confirms the order and the order is accepted.
- No product substitution is made without the customer’s explicit approval.
- Supplier, procurement, supplier invoice, and supplier payment management are outside V1.
- The user confirms that Facebook and Telegram are already connected to Chatwoot. Inbox IDs, webhook settings, and account-plan entitlements have not been inspected in the dashboard.
- Supabase, Appsmith, n8n, and Chatwoot remain cloud services. This document does not change or deploy any cloud resources.

## 3. V1 Objectives

1. Maintain customer profiles, contact methods, order history, and interaction history.
2. Maintain a product catalog with prices and sales units.
3. Track physical stock, reserved quantities, available quantities, and the reasons for manual stock adjustments.
4. Track an order from inquiry and customer confirmation through preparation and delivery, cancellation, or delivery failure.
5. Record the delivery agent, delivery status and times, and the cash collected on delivery.
6. Use synthetic data only for demos and initial verification.

## 4. Roles

| Role | V1 responsibilities |
|---|---|
| Store employee / Owner | Manage customers, products, stock, orders, confirmation, collection, and delivery records |
| Delivery agent | Deliver assigned orders; represented as an operational record. A NEXUS login is not assumed for V1 |
| Customer | Request products and confirm final items, quantities, prices, address, and any proposed substitution |

## 5. Functional Requirements

| ID | Requirement |
|---|---|
| BR-001 | Maintain a customer profile with one or more contact methods or channel identifiers. Do not automatically merge people using display name alone. |
| BR-002 | Record a product inquiry or purchase intent and link it to the customer and, when available, the originating conversation. An inquiry alone is not a confirmed order. |
| BR-003 | Maintain a product catalog with name, active status, sales unit, and price. SKU/barcode and category fields may be used when available. |
| BR-004 | Record physical stock and manual stock movements, including quantity, reason, time, and employee. V1 has no supplier purchasing or receiving workflow. |
| BR-005 | Calculate sellable availability after subtracting active reservations from physical stock. |
| BR-006 | Store order line quantities and the unit price at confirmation so later catalog price changes do not rewrite order history. |
| BR-007 | Do not confirm an order until products, prices, quantities, and delivery address have been reviewed with and accepted by the customer. |
| BR-008 | Reserve ordered quantities at confirmation and release them on cancellation, subject to the returned-goods check when the order has left the store. |
| BR-009 | Support cash on delivery and record the amount collected and collection time. V1 has no payment gateway or accounts receivable module. |
| BR-010 | Assign a store delivery agent and record delivery status, dispatch and delivery times, and a failure reason when applicable. |
| BR-011 | Keep a basic activity history for important customer, order, and stock changes, including who made the change. |
| BR-012 | Provide consistent synthetic demo records. Do not import real customer data or send real customer messages during the demo. |

## 6. Approved Business Rules

1. A customer message does not automatically create a confirmed order.
2. Products, quantities, or prices are not changed after stock review without the customer’s explicit approval.
3. A confirmed order reserves its quantities. Sellable availability equals physical stock minus active reservations.
4. Successful delivery consumes the reservation and reduces physical stock. Cancellation releases the reservation.
5. For a failed delivery, the employee records the reason and classifies the goods as returned and sellable, returned damaged, or lost. Keep the reservation during a retry; cancellation releases it and records any damaged/lost stock write-off.
6. Every manual stock correction is recorded as a movement with a reason; historical stock changes are not silently overwritten.
7. Demo data is synthetic. Real customer messaging is outside V1 demo tests.

## 7. Out of Scope for V1

- Supplier management, procurement, receiving, supplier invoices, and supplier payments.
- Wholesale sales or multiple stores/warehouses.
- Online payments, bank transfers, wallets, or full accounting.
- Automatic substitutions or order changes without customer approval.
- Multiple NEXUS login roles or separate delivery-agent accounts.
- Automated customer messaging before duplicate-event protection and message approval are in place.

## 8. Quality and Operational Requirements

- Enforce database permissions in a trusted layer; hiding UI controls is not access control.
- Any future webhook integration must handle duplicate events and retries without duplicating business effects.
- Reviewable migrations are required for database changes. Do not apply them to a Supabase cloud project before a separate review.
- Do not store API keys, secrets, or real personal data in repository files.
- Amounts and quantities must use precision appropriate to the store’s currency and product units. Currency, tax treatment, and fractional units are still open decisions.

## 9. V1 Defaults and Remaining Production Configuration

These defaults complete the V1 data model while keeping unconfirmed business details configurable:

- Store country is unset. Currency is stored in the single-store configuration. Synthetic demo prices use EGP as a clearly marked placeholder based on the user locale; replace it if the store uses another currency before real sales.
- V1 stores the final customer-approved price and does not calculate tax or issue tax invoices. Confirm the local tax treatment before production use.
- Quantities use three decimal places. Units include piece, kilogram, gram, liter, milliliter, pack, box, and other.
- Discounts, partial fulfillment, returns, and refunds are outside V1. A failed delivery can be retried or cancelled after the goods are inspected; damaged or lost goods are recorded as stock write-offs.
- Delivery fee is an optional amount stored on each order and defaults to zero. V1 stores a reusable customer address and a delivery-address snapshot on the order; no zone-based fee calculation is included.
- Match customers using channel-specific external identifiers and normalized contact details. Never merge automatically; ambiguous matches require employee review.
- Delivery agents are operational records without NEXUS login accounts in V1.

Before production use, confirm the store country/currency and tax treatment. The schema supports changing the configured currency without changing its relational structure.

## 10. Technical Information Needed Before Cloud Changes

- Phase 1 Supabase migration files now exist locally, but have not been applied. The current database audit does not identify a target project or verify its existing schema, policies, or migration history.
- This does not block drafting the ERD or local migration files. Before applying any migration, identify the intended development project and review a schema-only export or the existing migrations. Confirm the target environment is not production.
- Do not share database passwords, service-role keys, or other secrets. A project reference and a non-secret schema export are sufficient for review.
- Before the UI security phase, settle how Appsmith will convey the signed-in employee identity to a trusted Supabase/API layer so row-level security can be enforced.
- Before the messaging integration phase, record the existing Chatwoot Facebook and Telegram inbox identifiers, inspect webhook settings, and agree on a test event. The connection itself is confirmed by the user; account-plan entitlement and technical configuration remain to be checked.

## 11. Acceptance Criteria for V1

- The employee can create a customer and product and record synthetic opening stock.
- The system cannot confirm an order that exceeds available stock after active reservations are counted.
- The customer has accepted the final price, quantities, and address before confirmation.
- Stock reservation, release, and consumption are traceable.
- A demo order can be completed with an assigned agent, delivery record, and cash collection.
- Demo flows use synthetic data and send no real customer messages.
