# Business Process Workflows — NEXUS Retail CRM V1

**Status:** Business workflows approved by the user on 2026-11-27; the database design package is prepared locally and awaits Development-project verification before deployment.  
**Related document:** docs/BRD.md  
**Version:** 0.2 (English) — 2026-11-27

## 1. Receive an Inquiry or Purchase Intent

1. A customer sends a message through Facebook or Telegram, or contacts the store through another manual channel.
2. The employee sees the conversation in the connected Facebook or Telegram inbox in Chatwoot, as confirmed by the user. Programmatic NEXUS integration is deferred; inbox identifiers, webhooks, and plan entitlements still need inspection.
3. The employee searches for the customer using a reliable contact method. If no match is found, the employee creates a customer record without merging records based on name alone.
4. The employee records the inquiry and links it to the customer and the conversation/channel reference when available.
5. The employee classifies it as a general inquiry or purchase intent. An inquiry alone does not create a confirmed order.

## 2. Prepare an Order and Obtain Customer Approval

1. The employee adds requested products and quantities to an order in Draft or Awaiting Customer Confirmation.
2. The employee checks each product’s physical stock and sellable availability after active reservations.
3. If stock is insufficient, the employee contacts the customer with the available quantity or a proposed substitute. The order is not changed before the customer explicitly approves.
4. The employee confirms final quantities, prices, delivery address, any agreed delivery fee, and cash on delivery as the payment method.
5. The customer approves the order contents. The employee records the approval and its context.
6. On confirmation, the system reserves all required quantities as one operation. If any item can no longer be reserved, confirmation is not completed and the employee reviews the available choices with the customer.
7. Changes after confirmation require cancellation and a newly approved order in V1. Partial fulfillment is not supported.

## 3. Prepare and Deliver the Order

1. The employee prepares a confirmed order and updates its status to Picking, then Packed and Ready for Delivery.
2. The employee assigns a store delivery agent and records the dispatch time.
3. On successful delivery, the employee or agent records delivery time, cash collected, and any relevant customer notes.
4. The system completes the reservation, reduces physical stock by the delivered quantities, and records the activity on the customer and order histories.
5. If delivery fails, the employee records the reason. The reservation remains active while a retry is planned. If the order is cancelled, the employee records whether the goods returned in sellable condition, returned damaged, or were lost; cancellation releases the reservation and posts any damage or loss write-off.

## 4. Proposed Order Statuses

| Status | Meaning | Typical next state |
|---|---|---|
| Draft | The employee is assembling the order | Awaiting Customer Confirmation |
| Awaiting Customer Confirmation | Waiting for approval of items, price, and address | Confirmed or Cancelled |
| Confirmed | The customer approved and quantities were reserved | Picking or Cancelled |
| Picking | The order is being prepared | Packed or Cancelled |
| Packed | Preparation is complete | Ready for Delivery |
| Ready for Delivery | The order can be handed to the delivery agent | Out for Delivery |
| Out for Delivery | The order has left the store | Delivered or Delivery Failed |
| Delivered | The order was delivered and collection was recorded | Final state |
| Delivery Failed | Delivery was unsuccessful and the reason was recorded | Retry or Cancelled after return inspection |
| Cancelled | The order was cancelled and reservations were reconciled | Final state |

Delivered and Cancelled are terminal states in V1. Partial fulfillment and returns/refunds are out of scope; failed-delivery goods must be classified before cancellation. Add further statuses only when there is an approved operational need.

## 5. Inventory Workflow

- Track physical stock and reservations associated with confirmed order lines.
- Sellable availability = physical stock − active reservations.
- Confirmation creates a reservation; successful delivery consumes the reservation and reduces physical stock.
- Cancellation releases the reservation. If goods have left the store and are returned, the employee checks their condition before making them available again.
- Record every manual receipt, damage, or correction as a stock movement with a reason, time, and employee.

## 6. Exception Handling

| Situation | Operational response |
|---|---|
| Customer has not approved | Keep the order awaiting approval; do not reserve quantities |
| Product is unavailable | Contact the customer and wait for approval of a quantity or substitute; never substitute automatically |
| Availability changes before confirmation | Do not confirm; present the current choices to the customer |
| Order is cancelled before dispatch | Cancel, release its reservation, and record the reason |
| Delivery fails | Record the reason; keep the reservation during a retry, or classify the goods as sellable, damaged, or lost when cancelling and release/write off stock accordingly |
| Collected amount differs from the order total | Record the actual amount and a note explaining the difference for review |
| A confirmed order needs an item/quantity change | Cancel the original order and create a replacement order for customer approval; do not edit confirmed lines |

## 7. Automation Boundaries for This Phase

- These workflows describe business behavior; they do not configure Chatwoot, n8n, or Appsmith.
- Do not send automated messages to Facebook or Telegram during design or the demo.
- Later webhook handling must tolerate duplicate events and retries and store the external event reference.

## 8. Production Setup and Future Integration Inputs

1. Set the real store country/currency and confirm local tax treatment before real sales.
2. Configure the store address and delivery fee defaults if they differ from the demo values.
3. Provide the target Supabase Development project and review its schema before applying migrations.
4. Record Chatwoot Inbox IDs and webhook details before linking real conversations.

The V1 design now uses configurable currency, three-decimal quantities, an optional order-level delivery fee, free-form address fields, manual identity review, and no tax/discount/returns module. The demo currency is an EGP placeholder only; production currency and tax treatment must be confirmed before real sales.
