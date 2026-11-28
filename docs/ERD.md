# Entity Relationship Diagram — NEXUS Retail CRM V1

**Status:** Phase 1 design baseline  
**Related documents:** docs/BRD.md, docs/BUSINESS_PROCESS_WORKFLOWS.md, docs/DATABASE_SCHEMA.md

## Diagram

~~~mermaid
erDiagram
    EMPLOYEES ||--o{ CUSTOMER_REQUESTS : assigns
    EMPLOYEES ||--o{ TASKS : owns
    EMPLOYEES ||--o{ ACTIVITIES : records
    EMPLOYEES ||--o{ ORDER_EVENTS : performs
    EMPLOYEES ||--o{ AUDIT_EVENTS : acts

    CUSTOMERS ||--o{ CUSTOMER_CONTACTS : has
    CUSTOMERS ||--o{ CUSTOMER_ADDRESSES : has
    CUSTOMERS ||--o{ CONVERSATIONS : contacts_through
    CUSTOMERS ||--o{ CUSTOMER_REQUESTS : raises
    CUSTOMERS ||--o{ ORDERS : places
    CUSTOMERS ||--o{ ACTIVITIES : appears_in
    CUSTOMERS ||--o{ TASKS : follows_up

    CONVERSATIONS ||--o{ CUSTOMER_REQUESTS : contains
    CUSTOMER_REQUESTS ||--o| ORDERS : converts_to
    CUSTOMER_REQUESTS ||--o{ ACTIVITIES : records
    CUSTOMER_REQUESTS ||--o{ TASKS : follows_up

    ORDERS ||--|{ ORDER_ITEMS : contains
    ORDERS ||--o{ ORDER_EVENTS : records
    ORDERS ||--o{ DELIVERY_ATTEMPTS : delivered_by
    ORDERS ||--o{ ACTIVITIES : appears_in
    ORDERS ||--o{ TASKS : follows_up

    PRODUCTS ||--o{ ORDER_ITEMS : sold_as
    PRODUCTS ||--o{ STOCK_MOVEMENTS : changes
    PRODUCTS ||--o{ STOCK_RESERVATIONS : reserved
    ORDER_ITEMS ||--o| STOCK_RESERVATIONS : reserves

    DELIVERY_AGENTS ||--o{ DELIVERY_ATTEMPTS : assigned
~~~

## Entity Groups

- **Customer and channel:** customers, customer_contacts, customer_addresses, conversations.
- **Work intake:** customer_requests; an order can originate from at most one request.
- **Catalog and inventory:** products, stock_movements, stock_reservations. Availability is calculated as physical stock minus active reservations.
- **Sales and delivery:** orders, order_items, delivery_agents, delivery_attempts, order_events.
- **Employee work and history:** employees, tasks, activities, audit_events.
- **Integration reliability:** integration_events stores provider event IDs and processing status for future idempotent webhooks.
- **Single-store configuration:** store_settings is a singleton configuration row; V1 has no branches or warehouse entities.

## Relationship and Deletion Rules

- A customer may have several contacts, addresses, conversations, requests, orders, activities, and tasks.
- A request may convert to zero or one order; orders may also be created without a request.
- An order must contain one or more order items before customer confirmation.
- Each order item may have one reservation record. Reservation status is active, released, or consumed.
- A cancelled order that followed a failed delivery stores the inspected-goods disposition: returned sellable, returned damaged, or lost.
- A delivery attempt belongs to one order and one store delivery agent. Failed attempts remain in history when a retry creates another attempt.
- Catalog products and employees referenced by business history are deactivated or archived instead of hard-deleted.
- Audit events are polymorphic and retain entity type and entity ID without duplicating customer message or contact values.
- Supplier, lead pipeline, branch, payment gateway, tax invoice, and returns modules are excluded from V1.
