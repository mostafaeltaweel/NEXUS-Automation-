-- NEXUS Retail CRM V1 — Phase 1 core schema
-- Apply only to a confirmed empty Development project.
BEGIN;

CREATE TABLE public.store_settings (
    id boolean PRIMARY KEY DEFAULT true CHECK (id),
    store_name text NOT NULL CHECK (btrim(store_name) <> ''),
    country_code text NULL CHECK (country_code IS NULL OR country_code ~ '^[A-Z]{2}$'),
    currency_code text NOT NULL DEFAULT 'EGP' CHECK (currency_code ~ '^[A-Z]{3}$'),
    timezone text NOT NULL DEFAULT 'UTC' CHECK (btrim(timezone) <> ''),
    demo_mode boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON COLUMN public.store_settings.currency_code IS
    'EGP is a demo-only placeholder until the store location/currency is confirmed.';
INSERT INTO public.store_settings (id, store_name, country_code, currency_code, timezone, demo_mode)
VALUES (true, 'NEXUS Demo Store', NULL, 'EGP', 'UTC', true);

CREATE TABLE public.employees (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    auth_user_id uuid UNIQUE REFERENCES auth.users(id) ON DELETE SET NULL,
    display_name text NOT NULL CHECK (btrim(display_name) <> ''),
    role text NOT NULL DEFAULT 'owner'
        CHECK (role IN ('owner', 'sales_manager', 'sales_agent', 'support_agent')),
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.customers (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    display_name text NOT NULL CHECK (btrim(display_name) <> ''),
    notes text NULL,
    created_by_employee_id uuid NULL REFERENCES public.employees(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    archived_at timestamptz NULL
);

CREATE TABLE public.customer_contacts (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    customer_id uuid NOT NULL REFERENCES public.customers(id) ON DELETE RESTRICT,
    channel text NOT NULL CHECK (channel IN ('phone', 'email', 'facebook', 'telegram', 'other')),
    contact_value text NOT NULL CHECK (btrim(contact_value) <> ''),
    normalized_value text NULL,
    external_contact_id text NULL,
    is_primary boolean NOT NULL DEFAULT false,
    is_verified boolean NOT NULL DEFAULT false,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.customer_addresses (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    customer_id uuid NOT NULL REFERENCES public.customers(id) ON DELETE RESTRICT,
    label text NULL,
    recipient_name text NULL,
    contact_phone text NULL,
    address_line text NOT NULL CHECK (btrim(address_line) <> ''),
    area text NULL,
    city text NOT NULL CHECK (btrim(city) <> ''),
    postal_code text NULL,
    delivery_instructions text NULL,
    is_default boolean NOT NULL DEFAULT false,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.conversations (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    customer_id uuid NOT NULL REFERENCES public.customers(id) ON DELETE RESTRICT,
    channel text NOT NULL CHECK (channel IN ('facebook', 'telegram', 'manual', 'other')),
    provider text NOT NULL DEFAULT 'chatwoot'
        CHECK (provider IN ('chatwoot', 'demo', 'manual', 'other')),
    external_account_id text NULL,
    external_inbox_id text NULL,
    external_conversation_id text NULL,
    status text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'resolved', 'closed')),
    last_message_at timestamptz NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.customer_requests (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    customer_id uuid NOT NULL REFERENCES public.customers(id) ON DELETE RESTRICT,
    conversation_id uuid NULL REFERENCES public.conversations(id) ON DELETE SET NULL,
    request_type text NOT NULL CHECK (request_type IN ('inquiry', 'purchase')),
    status text NOT NULL DEFAULT 'new'
        CHECK (status IN ('new', 'in_progress', 'waiting_for_customer', 'waiting_for_stock', 'resolved', 'converted_to_order', 'cancelled')),
    subject text NULL,
    notes text NULL,
    assigned_employee_id uuid NULL REFERENCES public.employees(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    resolved_at timestamptz NULL
);

CREATE TABLE public.products (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    sku text NULL,
    barcode text NULL,
    name text NOT NULL CHECK (btrim(name) <> ''),
    category text NULL,
    unit_code text NOT NULL
        CHECK (unit_code IN ('piece', 'kg', 'g', 'l', 'ml', 'pack', 'box', 'other')),
    unit_price numeric(14,2) NOT NULL DEFAULT 0 CHECK (unit_price >= 0),
    description text NULL,
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    archived_at timestamptz NULL
);

CREATE TABLE public.orders (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_number bigint GENERATED BY DEFAULT AS IDENTITY UNIQUE,
    customer_id uuid NOT NULL REFERENCES public.customers(id) ON DELETE RESTRICT,
    request_id uuid NULL UNIQUE REFERENCES public.customer_requests(id) ON DELETE SET NULL,
    status text NOT NULL DEFAULT 'draft'
        CHECK (status IN ('draft', 'awaiting_customer_confirmation', 'confirmed', 'picking', 'packed', 'ready_for_delivery', 'out_for_delivery', 'delivery_failed', 'delivered', 'cancelled')),
    currency_code text NOT NULL DEFAULT 'EGP' CHECK (currency_code ~ '^[A-Z]{3}$'),
    payment_method text NOT NULL DEFAULT 'cash_on_delivery'
        CHECK (payment_method = 'cash_on_delivery'),
    delivery_fee numeric(14,2) NOT NULL DEFAULT 0 CHECK (delivery_fee >= 0),
    delivery_recipient text NULL,
    delivery_phone text NULL,
    delivery_address_line text NULL,
    delivery_area text NULL,
    delivery_city text NULL,
    delivery_postal_code text NULL,
    delivery_instructions text NULL,
    submitted_at timestamptz NULL,
    customer_approved_at timestamptz NULL,
    customer_approval_channel text NULL
        CHECK (customer_approval_channel IS NULL OR customer_approval_channel IN ('phone', 'facebook', 'telegram', 'in_person', 'other')),
    customer_approval_reference text NULL,
    confirmed_at timestamptz NULL,
    confirmed_by_employee_id uuid NULL REFERENCES public.employees(id) ON DELETE SET NULL,
    cancellation_reason text NULL,
    cancelled_at timestamptz NULL,
    failed_delivery_disposition text NULL
        CHECK (failed_delivery_disposition IS NULL OR failed_delivery_disposition IN ('returned_sellable', 'returned_damaged', 'lost')),
    created_by_employee_id uuid NULL REFERENCES public.employees(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CHECK (
        status NOT IN ('confirmed', 'picking', 'packed', 'ready_for_delivery', 'out_for_delivery', 'delivery_failed', 'delivered')
        OR (
            customer_approved_at IS NOT NULL
            AND confirmed_at IS NOT NULL
            AND customer_approval_channel IS NOT NULL
            AND delivery_address_line IS NOT NULL
            AND btrim(delivery_address_line) <> ''
            AND delivery_city IS NOT NULL
            AND btrim(delivery_city) <> ''
        )
    ),
    CHECK (
        status <> 'cancelled'
        OR (cancelled_at IS NOT NULL AND cancellation_reason IS NOT NULL AND btrim(cancellation_reason) <> '')
    )
);

CREATE TABLE public.order_items (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE RESTRICT,
    product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE RESTRICT,
    product_name_snapshot text NOT NULL CHECK (btrim(product_name_snapshot) <> ''),
    unit_code_snapshot text NOT NULL
        CHECK (unit_code_snapshot IN ('piece', 'kg', 'g', 'l', 'ml', 'pack', 'box', 'other')),
    quantity numeric(14,3) NOT NULL CHECK (quantity > 0),
    unit_price numeric(14,2) NOT NULL CHECK (unit_price >= 0),
    line_total numeric(14,2) GENERATED ALWAYS AS (round(quantity * unit_price, 2)) STORED,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (order_id, product_id)
);

CREATE TABLE public.stock_movements (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE RESTRICT,
    movement_type text NOT NULL CHECK (movement_type IN ('opening', 'adjustment', 'delivery', 'damage', 'loss')),
    quantity_delta numeric(14,3) NOT NULL CHECK (quantity_delta <> 0),
    reason text NOT NULL CHECK (btrim(reason) <> ''),
    order_id uuid NULL REFERENCES public.orders(id) ON DELETE RESTRICT,
    created_by_employee_id uuid NULL REFERENCES public.employees(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    CHECK (
        (movement_type = 'opening' AND quantity_delta > 0)
        OR (movement_type IN ('delivery', 'damage', 'loss') AND quantity_delta < 0)
        OR movement_type = 'adjustment'
    ),
    CHECK (movement_type <> 'delivery' OR order_id IS NOT NULL)
);

CREATE TABLE public.stock_reservations (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_item_id uuid NOT NULL UNIQUE REFERENCES public.order_items(id) ON DELETE RESTRICT,
    product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE RESTRICT,
    quantity numeric(14,3) NOT NULL CHECK (quantity > 0),
    status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'released', 'consumed')),
    created_by_employee_id uuid NULL REFERENCES public.employees(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    resolved_at timestamptz NULL,
    CHECK ((status = 'active' AND resolved_at IS NULL) OR (status <> 'active' AND resolved_at IS NOT NULL))
);

CREATE TABLE public.delivery_agents (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    display_name text NOT NULL CHECK (btrim(display_name) <> ''),
    contact_phone text NULL,
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.delivery_attempts (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE RESTRICT,
    attempt_number integer NOT NULL CHECK (attempt_number > 0),
    delivery_agent_id uuid NOT NULL REFERENCES public.delivery_agents(id) ON DELETE RESTRICT,
    status text NOT NULL DEFAULT 'out_for_delivery' CHECK (status IN ('out_for_delivery', 'failed', 'delivered')),
    assigned_at timestamptz NOT NULL DEFAULT now(),
    dispatched_at timestamptz NOT NULL DEFAULT now(),
    delivered_at timestamptz NULL,
    failed_at timestamptz NULL,
    failure_reason text NULL,
    cash_collected numeric(14,2) NULL CHECK (cash_collected IS NULL OR cash_collected >= 0),
    cash_collection_note text NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (order_id, attempt_number),
    CHECK (
        (status = 'out_for_delivery' AND delivered_at IS NULL AND failed_at IS NULL)
        OR (status = 'failed' AND failed_at IS NOT NULL AND failure_reason IS NOT NULL)
        OR (status = 'delivered' AND delivered_at IS NOT NULL AND cash_collected IS NOT NULL)
    )
);

CREATE TABLE public.tasks (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    title text NOT NULL CHECK (btrim(title) <> ''),
    description text NULL,
    status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'in_progress', 'completed', 'cancelled')),
    priority text NOT NULL DEFAULT 'normal' CHECK (priority IN ('low', 'normal', 'high')),
    due_at timestamptz NULL,
    customer_id uuid NULL REFERENCES public.customers(id) ON DELETE RESTRICT,
    request_id uuid NULL REFERENCES public.customer_requests(id) ON DELETE RESTRICT,
    order_id uuid NULL REFERENCES public.orders(id) ON DELETE RESTRICT,
    assigned_employee_id uuid NULL REFERENCES public.employees(id) ON DELETE SET NULL,
    completed_at timestamptz NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.activities (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    customer_id uuid NULL REFERENCES public.customers(id) ON DELETE RESTRICT,
    request_id uuid NULL REFERENCES public.customer_requests(id) ON DELETE RESTRICT,
    order_id uuid NULL REFERENCES public.orders(id) ON DELETE RESTRICT,
    activity_type text NOT NULL
        CHECK (activity_type IN ('note', 'call', 'message_inbound', 'message_outbound', 'status_change', 'stock_followup')),
    summary text NOT NULL CHECK (btrim(summary) <> ''),
    details text NULL,
    occurred_at timestamptz NOT NULL DEFAULT now(),
    actor_employee_id uuid NULL REFERENCES public.employees(id) ON DELETE SET NULL,
    CHECK (customer_id IS NOT NULL OR request_id IS NOT NULL OR order_id IS NOT NULL)
);

CREATE TABLE public.order_events (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE RESTRICT,
    event_type text NOT NULL CHECK (event_type IN ('created', 'status_changed', 'confirmed', 'delivered', 'cancelled')),
    from_status text NULL,
    to_status text NULL,
    actor_employee_id uuid NULL REFERENCES public.employees(id) ON DELETE SET NULL,
    metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
    occurred_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.audit_events (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    entity_type text NOT NULL,
    entity_id text NOT NULL,
    operation text NOT NULL CHECK (operation IN ('insert', 'update', 'delete')),
    changed_fields text[] NOT NULL DEFAULT ARRAY[]::text[],
    actor_employee_id uuid NULL REFERENCES public.employees(id) ON DELETE SET NULL,
    correlation_id text NULL,
    occurred_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.integration_events (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    provider text NOT NULL CHECK (provider IN ('chatwoot', 'n8n', 'demo', 'other')),
    external_account_id text NULL,
    external_event_id text NOT NULL CHECK (btrim(external_event_id) <> ''),
    event_type text NOT NULL CHECK (btrim(event_type) <> ''),
    direction text NOT NULL CHECK (direction IN ('inbound', 'outbound')),
    payload_hash text NULL,
    status text NOT NULL DEFAULT 'received'
        CHECK (status IN ('received', 'processing', 'processed', 'failed', 'ignored')),
    attempt_count integer NOT NULL DEFAULT 0 CHECK (attempt_count >= 0),
    sanitized_metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
    last_error_code text NULL,
    received_at timestamptz NOT NULL DEFAULT now(),
    processed_at timestamptz NULL,
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX customer_contacts_external_id_uq
    ON public.customer_contacts (channel, external_contact_id)
    WHERE external_contact_id IS NOT NULL;
CREATE INDEX customer_contacts_normalized_lookup_idx
    ON public.customer_contacts (channel, normalized_value)
    WHERE normalized_value IS NOT NULL;
CREATE INDEX customer_contacts_customer_idx ON public.customer_contacts (customer_id);
CREATE INDEX customers_display_name_idx ON public.customers (display_name);
CREATE UNIQUE INDEX customer_addresses_one_default_uq
    ON public.customer_addresses (customer_id) WHERE is_default;
CREATE INDEX customer_addresses_customer_idx ON public.customer_addresses (customer_id);

CREATE UNIQUE INDEX conversations_external_id_uq
    ON public.conversations (provider, COALESCE(external_account_id, ''), external_conversation_id)
    WHERE external_conversation_id IS NOT NULL;
CREATE INDEX conversations_customer_recent_idx ON public.conversations (customer_id, last_message_at DESC);
CREATE INDEX customer_requests_queue_idx ON public.customer_requests (status, created_at DESC);
CREATE INDEX customer_requests_customer_idx ON public.customer_requests (customer_id, created_at DESC);
CREATE INDEX customer_requests_assignee_idx ON public.customer_requests (assigned_employee_id, status);

CREATE UNIQUE INDEX products_sku_uq ON public.products (sku) WHERE sku IS NOT NULL;
CREATE UNIQUE INDEX products_barcode_uq ON public.products (barcode) WHERE barcode IS NOT NULL;
CREATE INDEX products_active_category_idx ON public.products (category, name) WHERE is_active;

CREATE INDEX orders_customer_recent_idx ON public.orders (customer_id, created_at DESC);
CREATE INDEX orders_status_recent_idx ON public.orders (status, created_at DESC);
CREATE INDEX orders_request_idx ON public.orders (request_id) WHERE request_id IS NOT NULL;
CREATE INDEX order_items_order_idx ON public.order_items (order_id);
CREATE INDEX order_items_product_idx ON public.order_items (product_id);
CREATE INDEX stock_movements_product_recent_idx ON public.stock_movements (product_id, created_at DESC);
CREATE INDEX stock_movements_order_idx ON public.stock_movements (order_id) WHERE order_id IS NOT NULL;
CREATE INDEX stock_reservations_product_status_idx ON public.stock_reservations (product_id, status);
CREATE INDEX delivery_attempts_order_idx ON public.delivery_attempts (order_id, attempt_number DESC);
CREATE UNIQUE INDEX delivery_attempts_one_active_uq
    ON public.delivery_attempts (order_id) WHERE status = 'out_for_delivery';
CREATE INDEX delivery_attempts_agent_recent_idx ON public.delivery_attempts (delivery_agent_id, dispatched_at DESC);
CREATE INDEX tasks_open_due_idx ON public.tasks (status, due_at) WHERE status IN ('pending', 'in_progress');
CREATE INDEX tasks_assignee_due_idx ON public.tasks (assigned_employee_id, due_at);
CREATE INDEX activities_customer_recent_idx ON public.activities (customer_id, occurred_at DESC) WHERE customer_id IS NOT NULL;
CREATE INDEX activities_order_recent_idx ON public.activities (order_id, occurred_at DESC) WHERE order_id IS NOT NULL;
CREATE INDEX order_events_order_recent_idx ON public.order_events (order_id, occurred_at DESC);
CREATE INDEX audit_events_entity_recent_idx ON public.audit_events (entity_type, entity_id, occurred_at DESC);
CREATE UNIQUE INDEX integration_events_external_id_uq
    ON public.integration_events (provider, COALESCE(external_account_id, ''), external_event_id);
CREATE INDEX integration_events_processing_idx ON public.integration_events (status, received_at)
    WHERE status IN ('received', 'processing', 'failed');

ALTER TABLE public.store_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.employees ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer_contacts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer_addresses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.conversations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.products ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.order_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.stock_movements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.stock_reservations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.delivery_agents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.delivery_attempts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tasks ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.activities ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.order_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.integration_events ENABLE ROW LEVEL SECURITY;

COMMIT;
