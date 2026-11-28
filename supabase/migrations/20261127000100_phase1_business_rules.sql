-- NEXUS Retail CRM V1 — Phase 1 transactional rules, audit, and views
BEGIN;

CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog, public
AS $$
BEGIN
    NEW.updated_at := now();
    RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.current_employee_id()
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
    SELECT e.id
    FROM public.employees AS e
    WHERE e.auth_user_id = auth.uid()
      AND e.is_active
    LIMIT 1
$$;

CREATE OR REPLACE FUNCTION public.require_active_owner_employee_id()
RETURNS uuid
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_employee_id uuid;
BEGIN
    SELECT e.id INTO v_employee_id
    FROM public.employees AS e
    WHERE e.auth_user_id = auth.uid()
      AND e.is_active
      AND e.role = 'owner'
    LIMIT 1;

    IF v_employee_id IS NULL THEN
        RAISE EXCEPTION 'An active authenticated Owner employee is required'
            USING ERRCODE = '42501';
    END IF;
    RETURN v_employee_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.write_audit_event()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_old jsonb;
    v_new jsonb;
    v_entity_id text;
    v_changed_fields text[];
BEGIN
    IF TG_OP <> 'INSERT' THEN v_old := to_jsonb(OLD); END IF;
    IF TG_OP <> 'DELETE' THEN v_new := to_jsonb(NEW); END IF;
    v_entity_id := COALESCE(v_new ->> 'id', v_new ->> 'product_id', v_old ->> 'id', v_old ->> 'product_id');

    IF TG_OP = 'INSERT' THEN
        SELECT COALESCE(array_agg(k ORDER BY k), ARRAY[]::text[])
        INTO v_changed_fields
        FROM jsonb_object_keys(v_new) AS keys(k);
    ELSIF TG_OP = 'DELETE' THEN
        SELECT COALESCE(array_agg(k ORDER BY k), ARRAY[]::text[])
        INTO v_changed_fields
        FROM jsonb_object_keys(v_old) AS keys(k);
    ELSE
        SELECT COALESCE(array_agg(n.key ORDER BY n.key), ARRAY[]::text[])
        INTO v_changed_fields
        FROM jsonb_each(v_new) AS n
        FULL JOIN jsonb_each(v_old) AS o USING (key)
        WHERE n.value IS DISTINCT FROM o.value;
    END IF;

    INSERT INTO public.audit_events (entity_type, entity_id, operation, changed_fields, actor_employee_id)
    VALUES (TG_TABLE_NAME, COALESCE(v_entity_id, 'unknown'), lower(TG_OP), v_changed_fields, public.current_employee_id());

    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.guard_order_status_transition()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog, public
AS $$
BEGIN
    IF NEW.status = OLD.status THEN RETURN NEW; END IF;

    IF NOT (
        (OLD.status = 'draft' AND NEW.status IN ('awaiting_customer_confirmation', 'cancelled'))
        OR (OLD.status = 'awaiting_customer_confirmation' AND NEW.status IN ('confirmed', 'cancelled'))
        OR (OLD.status = 'confirmed' AND NEW.status IN ('picking', 'cancelled'))
        OR (OLD.status = 'picking' AND NEW.status IN ('packed', 'cancelled'))
        OR (OLD.status = 'packed' AND NEW.status IN ('ready_for_delivery', 'cancelled'))
        OR (OLD.status = 'ready_for_delivery' AND NEW.status IN ('out_for_delivery', 'cancelled'))
        OR (OLD.status = 'out_for_delivery' AND NEW.status IN ('delivered', 'delivery_failed'))
        OR (OLD.status = 'delivery_failed' AND NEW.status IN ('out_for_delivery', 'cancelled'))
    ) THEN
        RAISE EXCEPTION 'Invalid order status transition: % -> %', OLD.status, NEW.status
            USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.guard_order_confirmation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_store_currency text;
    v_request_customer_id uuid;
BEGIN
    IF TG_OP = 'INSERT' AND NEW.status <> 'draft' THEN
        RAISE EXCEPTION 'Orders must be created in Draft status' USING ERRCODE = '23514';
    END IF;

    IF TG_OP = 'INSERT' THEN
        SELECT currency_code INTO v_store_currency
        FROM public.store_settings WHERE id = true;
        IF v_store_currency IS NULL THEN
            RAISE EXCEPTION 'Store currency must be configured before creating orders' USING ERRCODE = '23514';
        END IF;
        NEW.currency_code := v_store_currency;
    END IF;

    IF NEW.request_id IS NOT NULL THEN
        SELECT customer_id INTO v_request_customer_id
        FROM public.customer_requests WHERE id = NEW.request_id;
        IF v_request_customer_id IS NULL OR v_request_customer_id <> NEW.customer_id THEN
            RAISE EXCEPTION 'The order customer must match its originating customer request'
                USING ERRCODE = '23514';
        END IF;
    END IF;

    IF NEW.status IN ('confirmed', 'picking', 'packed', 'ready_for_delivery', 'out_for_delivery', 'delivery_failed', 'delivered') THEN
        IF NEW.customer_approved_at IS NULL OR NEW.confirmed_at IS NULL
           OR NEW.customer_approval_channel IS NULL
           OR NEW.delivery_address_line IS NULL OR btrim(NEW.delivery_address_line) = ''
           OR NEW.delivery_city IS NULL OR btrim(NEW.delivery_city) = '' THEN
            RAISE EXCEPTION 'Customer approval and a complete delivery address are required before confirmation'
                USING ERRCODE = '23514';
        END IF;
    END IF;

    IF TG_OP = 'UPDATE' AND NEW.status = 'confirmed' AND OLD.status <> 'confirmed' THEN
        IF NOT EXISTS (SELECT 1 FROM public.order_items WHERE order_id = NEW.id) THEN
            RAISE EXCEPTION 'An order must contain at least one item before confirmation'
                USING ERRCODE = '23514';
        END IF;
        IF EXISTS (
            SELECT oi.id
            FROM public.order_items AS oi
            LEFT JOIN public.stock_reservations AS sr
              ON sr.order_item_id = oi.id AND sr.status = 'active'
            WHERE oi.order_id = NEW.id
            GROUP BY oi.id, oi.quantity
            HAVING COALESCE(SUM(sr.quantity), 0) <> oi.quantity
        ) THEN
            RAISE EXCEPTION 'Every order item must have a matching active stock reservation before confirmation'
                USING ERRCODE = '23514';
        END IF;
    END IF;

    IF TG_OP = 'UPDATE' AND OLD.status IN (
        'confirmed', 'picking', 'packed', 'ready_for_delivery', 'out_for_delivery', 'delivery_failed', 'delivered', 'cancelled'
    ) AND (
        NEW.customer_id IS DISTINCT FROM OLD.customer_id
        OR NEW.request_id IS DISTINCT FROM OLD.request_id
        OR NEW.currency_code IS DISTINCT FROM OLD.currency_code
        OR NEW.payment_method IS DISTINCT FROM OLD.payment_method
        OR NEW.delivery_fee IS DISTINCT FROM OLD.delivery_fee
        OR NEW.delivery_recipient IS DISTINCT FROM OLD.delivery_recipient
        OR NEW.delivery_phone IS DISTINCT FROM OLD.delivery_phone
        OR NEW.delivery_address_line IS DISTINCT FROM OLD.delivery_address_line
        OR NEW.delivery_area IS DISTINCT FROM OLD.delivery_area
        OR NEW.delivery_city IS DISTINCT FROM OLD.delivery_city
        OR NEW.delivery_postal_code IS DISTINCT FROM OLD.delivery_postal_code
        OR NEW.delivery_instructions IS DISTINCT FROM OLD.delivery_instructions
        OR NEW.customer_approved_at IS DISTINCT FROM OLD.customer_approved_at
        OR NEW.customer_approval_channel IS DISTINCT FROM OLD.customer_approval_channel
        OR NEW.customer_approval_reference IS DISTINCT FROM OLD.customer_approval_reference
        OR NEW.confirmed_at IS DISTINCT FROM OLD.confirmed_at
        OR NEW.confirmed_by_employee_id IS DISTINCT FROM OLD.confirmed_by_employee_id
    ) THEN
        RAISE EXCEPTION 'Customer-approved order details and evidence are immutable after confirmation'
            USING ERRCODE = '23514';
    END IF;

    IF NEW.status = 'cancelled' AND NEW.cancelled_at IS NULL THEN
        RAISE EXCEPTION 'Cancelled orders require cancelled_at' USING ERRCODE = '23514';
    END IF;
    IF NEW.status = 'cancelled' AND NULLIF(btrim(NEW.cancellation_reason), '') IS NULL THEN
        RAISE EXCEPTION 'Cancelled orders require a reason' USING ERRCODE = '23514';
    END IF;
    IF NEW.failed_delivery_disposition IS NOT NULL AND NEW.status <> 'cancelled' THEN
        RAISE EXCEPTION 'Failed-delivery disposition is recorded only when cancelling an order'
            USING ERRCODE = '23514';
    END IF;
    IF TG_OP = 'UPDATE' AND NEW.failed_delivery_disposition IS DISTINCT FROM OLD.failed_delivery_disposition THEN
        IF OLD.status <> 'delivery_failed' OR NEW.status <> 'cancelled' THEN
            RAISE EXCEPTION 'Failed-delivery disposition can only be recorded when cancelling a failed delivery'
                USING ERRCODE = '23514';
        END IF;
    END IF;
    IF TG_OP = 'UPDATE' AND OLD.status = 'delivery_failed' AND NEW.status = 'cancelled'
       AND NEW.failed_delivery_disposition IS NULL THEN
        RAISE EXCEPTION 'Cancelling a failed delivery requires an inspected-goods disposition'
            USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.guard_order_item_mutation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_order_id uuid;
    v_status text;
BEGIN
    IF TG_OP = 'UPDATE' AND NEW.order_id IS DISTINCT FROM OLD.order_id THEN
        RAISE EXCEPTION 'Order items cannot be moved between orders' USING ERRCODE = '23514';
    END IF;
    v_order_id := CASE WHEN TG_OP = 'DELETE' THEN OLD.order_id ELSE NEW.order_id END;
    SELECT status INTO v_status FROM public.orders WHERE id = v_order_id FOR UPDATE;
    IF v_status IS NULL OR v_status NOT IN ('draft', 'awaiting_customer_confirmation') THEN
        RAISE EXCEPTION 'Order items cannot be changed after customer confirmation'
            USING ERRCODE = '23514';
    END IF;
    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.prevent_event_mutation()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog, public
AS $$
BEGIN
    RAISE EXCEPTION 'Append-only ledger/event rows cannot be updated or deleted'
        USING ERRCODE = '23514';
END;
$$;

CREATE OR REPLACE FUNCTION public.guard_stock_movement()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_on_hand numeric(14,3);
    v_reserved numeric(14,3);
BEGIN
    PERFORM 1 FROM public.products WHERE id = NEW.product_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Product does not exist' USING ERRCODE = '23503'; END IF;

    SELECT COALESCE(SUM(quantity_delta), 0) INTO v_on_hand
    FROM public.stock_movements WHERE product_id = NEW.product_id;
    SELECT COALESCE(SUM(quantity), 0) INTO v_reserved
    FROM public.stock_reservations WHERE product_id = NEW.product_id AND status = 'active';

    IF v_on_hand + NEW.quantity_delta < v_reserved OR v_on_hand + NEW.quantity_delta < 0 THEN
        RAISE EXCEPTION 'Stock movement would reduce stock below active reservations'
            USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.guard_stock_reservation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_line_product_id uuid;
    v_line_quantity numeric(14,3);
    v_on_hand numeric(14,3);
    v_reserved numeric(14,3);
BEGIN
    IF TG_OP = 'UPDATE' AND (
        NEW.order_item_id IS DISTINCT FROM OLD.order_item_id
        OR NEW.product_id IS DISTINCT FROM OLD.product_id
        OR NEW.quantity IS DISTINCT FROM OLD.quantity
    ) THEN
        RAISE EXCEPTION 'Reservation identity and quantity are immutable' USING ERRCODE = '23514';
    END IF;
    PERFORM 1 FROM public.products WHERE id = NEW.product_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Product does not exist' USING ERRCODE = '23503'; END IF;

    SELECT product_id, quantity INTO v_line_product_id, v_line_quantity
    FROM public.order_items WHERE id = NEW.order_item_id;
    IF v_line_product_id IS NULL OR v_line_product_id <> NEW.product_id OR v_line_quantity <> NEW.quantity THEN
        RAISE EXCEPTION 'Reservation must match its order item product and quantity'
            USING ERRCODE = '23514';
    END IF;

    SELECT COALESCE(SUM(quantity_delta), 0) INTO v_on_hand
    FROM public.stock_movements WHERE product_id = NEW.product_id;
    SELECT COALESCE(SUM(quantity), 0) INTO v_reserved
    FROM public.stock_reservations
    WHERE product_id = NEW.product_id
      AND status = 'active'
      AND (TG_OP = 'INSERT' OR id <> NEW.id);

    IF NEW.status = 'active' AND v_on_hand < v_reserved + NEW.quantity THEN
        RAISE EXCEPTION 'Insufficient available stock for reservation'
            USING ERRCODE = '23514';
    END IF;
    IF NEW.status = 'active' AND NEW.resolved_at IS NOT NULL THEN
        RAISE EXCEPTION 'An active reservation cannot have resolved_at' USING ERRCODE = '23514';
    END IF;
    IF NEW.status <> 'active' AND NEW.resolved_at IS NULL THEN
        NEW.resolved_at := now();
    END IF;
    RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.log_order_event()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_event_type text;
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO public.order_events (order_id, event_type, to_status, actor_employee_id)
        VALUES (NEW.id, 'created', NEW.status, public.current_employee_id());
        RETURN NEW;
    END IF;

    IF NEW.status IS DISTINCT FROM OLD.status THEN
        v_event_type := CASE
            WHEN NEW.status = 'confirmed' THEN 'confirmed'
            WHEN NEW.status = 'delivered' THEN 'delivered'
            WHEN NEW.status = 'cancelled' THEN 'cancelled'
            ELSE 'status_changed'
        END;
        INSERT INTO public.order_events (order_id, event_type, from_status, to_status, actor_employee_id, metadata)
        VALUES (
            NEW.id, v_event_type, OLD.status, NEW.status, public.current_employee_id(),
            jsonb_build_object('approval_channel', NEW.customer_approval_channel)
        );
    END IF;
    RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.submit_order_for_confirmation(p_order_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_employee_id uuid;
    v_order public.orders%ROWTYPE;
BEGIN
    v_employee_id := public.require_active_owner_employee_id();
    SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Order not found' USING ERRCODE = 'P0002'; END IF;
    IF v_order.status <> 'draft' THEN RAISE EXCEPTION 'Only draft orders can be submitted' USING ERRCODE = '23514'; END IF;
    IF NOT EXISTS (SELECT 1 FROM public.order_items WHERE order_id = p_order_id) THEN
        RAISE EXCEPTION 'An order must contain at least one item' USING ERRCODE = '23514';
    END IF;

    UPDATE public.orders
    SET status = 'awaiting_customer_confirmation',
        submitted_at = now(),
        created_by_employee_id = COALESCE(created_by_employee_id, v_employee_id),
        updated_at = now()
    WHERE id = p_order_id;
    RETURN p_order_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.confirm_order(
    p_order_id uuid,
    p_approval_channel text,
    p_approval_reference text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_employee_id uuid;
    v_order public.orders%ROWTYPE;
    v_line record;
    v_on_hand numeric(14,3);
    v_reserved numeric(14,3);
BEGIN
    v_employee_id := public.require_active_owner_employee_id();
    SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Order not found' USING ERRCODE = 'P0002'; END IF;
    IF v_order.status IN ('confirmed', 'picking', 'packed', 'ready_for_delivery', 'out_for_delivery', 'delivery_failed', 'delivered') THEN
        RETURN p_order_id;
    END IF;
    IF v_order.status <> 'awaiting_customer_confirmation' THEN
        RAISE EXCEPTION 'Order is not awaiting customer confirmation' USING ERRCODE = '23514';
    END IF;
    IF p_approval_channel NOT IN ('phone', 'facebook', 'telegram', 'in_person', 'other') THEN
        RAISE EXCEPTION 'A valid customer approval channel is required' USING ERRCODE = '23514';
    END IF;
    IF v_order.delivery_address_line IS NULL OR btrim(v_order.delivery_address_line) = ''
       OR v_order.delivery_city IS NULL OR btrim(v_order.delivery_city) = '' THEN
        RAISE EXCEPTION 'A delivery address and city are required before confirmation' USING ERRCODE = '23514';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.order_items WHERE order_id = p_order_id) THEN
        RAISE EXCEPTION 'An order must contain at least one item' USING ERRCODE = '23514';
    END IF;

    PERFORM p.id
    FROM public.products AS p
    JOIN (
        SELECT DISTINCT oi.product_id
        FROM public.order_items AS oi
        WHERE oi.order_id = p_order_id
    ) AS requested ON requested.product_id = p.id
    ORDER BY p.id
    FOR UPDATE OF p;

    FOR v_line IN
        SELECT oi.product_id, SUM(oi.quantity) AS required_quantity
        FROM public.order_items AS oi
        WHERE oi.order_id = p_order_id
        GROUP BY oi.product_id
        ORDER BY oi.product_id
    LOOP
        SELECT COALESCE(SUM(sm.quantity_delta), 0) INTO v_on_hand
        FROM public.stock_movements AS sm WHERE sm.product_id = v_line.product_id;
        SELECT COALESCE(SUM(sr.quantity), 0) INTO v_reserved
        FROM public.stock_reservations AS sr
        WHERE sr.product_id = v_line.product_id AND sr.status = 'active';
        IF v_on_hand - v_reserved < v_line.required_quantity THEN
            RAISE EXCEPTION 'Insufficient available stock for product %', v_line.product_id
                USING ERRCODE = '23514';
        END IF;
    END LOOP;

    INSERT INTO public.stock_reservations (order_item_id, product_id, quantity, status, created_by_employee_id)
    SELECT oi.id, oi.product_id, oi.quantity, 'active', v_employee_id
    FROM public.order_items AS oi
    WHERE oi.order_id = p_order_id
    ORDER BY oi.product_id;

    UPDATE public.orders
    SET status = 'confirmed',
        customer_approved_at = now(),
        customer_approval_channel = p_approval_channel,
        customer_approval_reference = NULLIF(btrim(p_approval_reference), ''),
        confirmed_at = now(),
        confirmed_by_employee_id = v_employee_id,
        updated_at = now()
    WHERE id = p_order_id;
    UPDATE public.customer_requests
    SET status = 'converted_to_order', resolved_at = now(), updated_at = now()
    WHERE id = v_order.request_id;
    RETURN p_order_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.advance_order_fulfillment(p_order_id uuid, p_new_status text)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_employee_id uuid;
    v_order public.orders%ROWTYPE;
BEGIN
    v_employee_id := public.require_active_owner_employee_id();
    SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Order not found' USING ERRCODE = 'P0002'; END IF;
    IF NOT (
        (v_order.status = 'confirmed' AND p_new_status = 'picking')
        OR (v_order.status = 'picking' AND p_new_status = 'packed')
        OR (v_order.status = 'packed' AND p_new_status = 'ready_for_delivery')
    ) THEN
        RAISE EXCEPTION 'Invalid fulfillment transition' USING ERRCODE = '23514';
    END IF;
    UPDATE public.orders SET status = p_new_status, updated_at = now() WHERE id = p_order_id;
    RETURN p_order_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.start_delivery_attempt(p_order_id uuid, p_delivery_agent_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_employee_id uuid;
    v_order public.orders%ROWTYPE;
    v_attempt_id uuid;
    v_attempt_number integer;
BEGIN
    v_employee_id := public.require_active_owner_employee_id();
    SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Order not found' USING ERRCODE = 'P0002'; END IF;

    IF v_order.status = 'out_for_delivery' THEN
        SELECT id INTO v_attempt_id FROM public.delivery_attempts
        WHERE order_id = p_order_id AND status = 'out_for_delivery';
        IF v_attempt_id IS NULL THEN RAISE EXCEPTION 'Active delivery attempt not found' USING ERRCODE = '23514'; END IF;
        RETURN v_attempt_id;
    END IF;
    IF v_order.status NOT IN ('ready_for_delivery', 'delivery_failed') THEN
        RAISE EXCEPTION 'Order is not ready for dispatch or retry' USING ERRCODE = '23514';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.delivery_agents WHERE id = p_delivery_agent_id AND is_active) THEN
        RAISE EXCEPTION 'Active delivery agent not found' USING ERRCODE = '23503';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM public.stock_reservations AS sr
        JOIN public.order_items AS oi ON oi.id = sr.order_item_id
        WHERE oi.order_id = p_order_id AND sr.status = 'active'
    ) THEN
        RAISE EXCEPTION 'Active stock reservations are required before dispatch' USING ERRCODE = '23514';
    END IF;

    SELECT COALESCE(MAX(attempt_number), 0) + 1 INTO v_attempt_number
    FROM public.delivery_attempts WHERE order_id = p_order_id;
    INSERT INTO public.delivery_attempts (order_id, attempt_number, delivery_agent_id, status)
    VALUES (p_order_id, v_attempt_number, p_delivery_agent_id, 'out_for_delivery')
    RETURNING id INTO v_attempt_id;
    UPDATE public.orders SET status = 'out_for_delivery', updated_at = now() WHERE id = p_order_id;
    RETURN v_attempt_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.mark_delivery_failed(p_order_id uuid, p_failure_reason text)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_employee_id uuid;
    v_attempt_id uuid;
    v_order_status text;
BEGIN
    v_employee_id := public.require_active_owner_employee_id();
    SELECT status INTO v_order_status FROM public.orders WHERE id = p_order_id FOR UPDATE;
    IF v_order_status IS NULL THEN RAISE EXCEPTION 'Order not found' USING ERRCODE = 'P0002'; END IF;
    IF v_order_status = 'delivery_failed' THEN
        SELECT id INTO v_attempt_id FROM public.delivery_attempts
        WHERE order_id = p_order_id AND status = 'failed'
        ORDER BY attempt_number DESC LIMIT 1;
        RETURN v_attempt_id;
    END IF;
    IF v_order_status <> 'out_for_delivery' OR NULLIF(btrim(p_failure_reason), '') IS NULL THEN
        RAISE EXCEPTION 'A dispatched order and failure reason are required' USING ERRCODE = '23514';
    END IF;

    UPDATE public.delivery_attempts
    SET status = 'failed', failed_at = now(), failure_reason = btrim(p_failure_reason)
    WHERE order_id = p_order_id AND status = 'out_for_delivery'
    RETURNING id INTO v_attempt_id;
    IF v_attempt_id IS NULL THEN RAISE EXCEPTION 'Active delivery attempt not found' USING ERRCODE = '23514'; END IF;
    UPDATE public.orders SET status = 'delivery_failed', updated_at = now() WHERE id = p_order_id;
    RETURN v_attempt_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.complete_delivery(
    p_order_id uuid,
    p_cash_collected numeric,
    p_cash_collection_note text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_employee_id uuid;
    v_order_status text;
    v_attempt_id uuid;
    v_reservation record;
BEGIN
    v_employee_id := public.require_active_owner_employee_id();
    SELECT status INTO v_order_status FROM public.orders WHERE id = p_order_id FOR UPDATE;
    IF v_order_status IS NULL THEN RAISE EXCEPTION 'Order not found' USING ERRCODE = 'P0002'; END IF;
    IF v_order_status = 'delivered' THEN
        SELECT id INTO v_attempt_id FROM public.delivery_attempts
        WHERE order_id = p_order_id AND status = 'delivered'
        ORDER BY attempt_number DESC LIMIT 1;
        RETURN v_attempt_id;
    END IF;
    IF v_order_status <> 'out_for_delivery' OR p_cash_collected IS NULL OR p_cash_collected < 0 THEN
        RAISE EXCEPTION 'An active delivery and nonnegative cash collection are required' USING ERRCODE = '23514';
    END IF;

    SELECT id INTO v_attempt_id FROM public.delivery_attempts
    WHERE order_id = p_order_id AND status = 'out_for_delivery'
    FOR UPDATE;
    IF v_attempt_id IS NULL THEN RAISE EXCEPTION 'Active delivery attempt not found' USING ERRCODE = '23514'; END IF;

    PERFORM p.id
    FROM public.products AS p
    JOIN public.stock_reservations AS sr ON sr.product_id = p.id
    JOIN public.order_items AS oi ON oi.id = sr.order_item_id
    WHERE oi.order_id = p_order_id AND sr.status = 'active'
    ORDER BY p.id
    FOR UPDATE OF p;

    IF EXISTS (
        SELECT oi.id
        FROM public.order_items AS oi
        LEFT JOIN public.stock_reservations AS sr
          ON sr.order_item_id = oi.id AND sr.status = 'active'
        WHERE oi.order_id = p_order_id
        GROUP BY oi.id, oi.quantity
        HAVING COALESCE(SUM(sr.quantity), 0) <> oi.quantity
    ) THEN
        RAISE EXCEPTION 'All order items must have active reservations before delivery completion'
            USING ERRCODE = '23514';
    END IF;

    UPDATE public.stock_reservations AS sr
    SET status = 'consumed', resolved_at = now()
    FROM public.order_items AS oi
    WHERE sr.order_item_id = oi.id AND oi.order_id = p_order_id AND sr.status = 'active';

    FOR v_reservation IN
        SELECT oi.product_id, oi.quantity
        FROM public.order_items AS oi
        WHERE oi.order_id = p_order_id
        ORDER BY oi.product_id
    LOOP
        INSERT INTO public.stock_movements (
            product_id, movement_type, quantity_delta, reason, order_id, created_by_employee_id
        )
        VALUES (
            v_reservation.product_id, 'delivery', -v_reservation.quantity,
            'Delivered order ' || p_order_id::text, p_order_id, v_employee_id
        );
    END LOOP;

    UPDATE public.delivery_attempts
    SET status = 'delivered',
        delivered_at = now(),
        cash_collected = p_cash_collected,
        cash_collection_note = NULLIF(btrim(p_cash_collection_note), '')
    WHERE id = v_attempt_id;
    UPDATE public.orders SET status = 'delivered', updated_at = now() WHERE id = p_order_id;
    RETURN v_attempt_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.cancel_order(
    p_order_id uuid,
    p_reason text,
    p_failed_delivery_disposition text DEFAULT 'not_applicable'
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_employee_id uuid;
    v_order public.orders%ROWTYPE;
BEGIN
    v_employee_id := public.require_active_owner_employee_id();
    SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Order not found' USING ERRCODE = 'P0002'; END IF;
    IF v_order.status = 'cancelled' THEN RETURN p_order_id; END IF;
    IF v_order.status = 'delivered' THEN RAISE EXCEPTION 'Delivered orders cannot be cancelled' USING ERRCODE = '23514'; END IF;
    IF v_order.status = 'out_for_delivery' THEN
        RAISE EXCEPTION 'Mark the delivery failed and inspect returned goods before cancelling'
            USING ERRCODE = '23514';
    END IF;
    IF v_order.status = 'delivery_failed'
       AND COALESCE(p_failed_delivery_disposition, '') NOT IN ('returned_sellable', 'returned_damaged', 'lost') THEN
        RAISE EXCEPTION 'Specify the inspected outcome for goods from a failed delivery'
            USING ERRCODE = '23514';
    END IF;
    IF v_order.status <> 'delivery_failed'
       AND COALESCE(p_failed_delivery_disposition, 'not_applicable') <> 'not_applicable' THEN
        RAISE EXCEPTION 'Failed-delivery disposition is only valid for a failed delivery'
            USING ERRCODE = '23514';
    END IF;
    IF NULLIF(btrim(p_reason), '') IS NULL THEN
        RAISE EXCEPTION 'A cancellation reason is required' USING ERRCODE = '23514';
    END IF;

    UPDATE public.stock_reservations AS sr
    SET status = 'released', resolved_at = now()
    FROM public.order_items AS oi
    WHERE sr.order_item_id = oi.id AND oi.order_id = p_order_id AND sr.status = 'active';

    IF p_failed_delivery_disposition IN ('returned_damaged', 'lost') THEN
        INSERT INTO public.stock_movements (
            product_id, movement_type, quantity_delta, reason, order_id, created_by_employee_id
        )
        SELECT oi.product_id,
               CASE p_failed_delivery_disposition WHEN 'lost' THEN 'loss' ELSE 'damage' END,
               -oi.quantity,
               'Failed delivery disposition: ' || p_failed_delivery_disposition || '; order ' || p_order_id::text,
               p_order_id, v_employee_id
        FROM public.order_items AS oi
        WHERE oi.order_id = p_order_id;
    END IF;

    UPDATE public.orders
    SET status = 'cancelled',
        cancellation_reason = btrim(p_reason),
        cancelled_at = now(),
        failed_delivery_disposition = CASE
            WHEN v_order.status = 'delivery_failed' THEN p_failed_delivery_disposition
            ELSE NULL
        END,
        updated_at = now()
    WHERE id = p_order_id;
    RETURN p_order_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_stock_adjustment(
    p_product_id uuid,
    p_quantity_delta numeric,
    p_reason text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_employee_id uuid;
    v_movement_id uuid;
BEGIN
    v_employee_id := public.require_active_owner_employee_id();
    IF p_quantity_delta IS NULL OR p_quantity_delta = 0 OR NULLIF(btrim(p_reason), '') IS NULL THEN
        RAISE EXCEPTION 'A nonzero quantity and reason are required' USING ERRCODE = '23514';
    END IF;
    INSERT INTO public.stock_movements (
        product_id, movement_type, quantity_delta, reason, created_by_employee_id
    )
    VALUES (p_product_id, 'adjustment', p_quantity_delta, btrim(p_reason), v_employee_id)
    RETURNING id INTO v_movement_id;
    RETURN v_movement_id;
END;
$$;

CREATE TRIGGER store_settings_updated_at BEFORE UPDATE ON public.store_settings
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE TRIGGER employees_updated_at BEFORE UPDATE ON public.employees
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE TRIGGER customers_updated_at BEFORE UPDATE ON public.customers
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE TRIGGER customer_addresses_updated_at BEFORE UPDATE ON public.customer_addresses
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE TRIGGER conversations_updated_at BEFORE UPDATE ON public.conversations
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE TRIGGER customer_requests_updated_at BEFORE UPDATE ON public.customer_requests
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE TRIGGER products_updated_at BEFORE UPDATE ON public.products
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE TRIGGER orders_updated_at BEFORE UPDATE ON public.orders
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE TRIGGER tasks_updated_at BEFORE UPDATE ON public.tasks
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE TRIGGER delivery_agents_updated_at BEFORE UPDATE ON public.delivery_agents
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE TRIGGER integration_events_updated_at BEFORE UPDATE ON public.integration_events
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER order_status_transition_guard BEFORE UPDATE OF status ON public.orders
    FOR EACH ROW EXECUTE FUNCTION public.guard_order_status_transition();
CREATE TRIGGER order_confirmation_guard BEFORE INSERT OR UPDATE ON public.orders
    FOR EACH ROW EXECUTE FUNCTION public.guard_order_confirmation();
CREATE TRIGGER order_item_mutation_guard BEFORE INSERT OR UPDATE OR DELETE ON public.order_items
    FOR EACH ROW EXECUTE FUNCTION public.guard_order_item_mutation();
CREATE TRIGGER stock_movement_guard BEFORE INSERT ON public.stock_movements
    FOR EACH ROW EXECUTE FUNCTION public.guard_stock_movement();
CREATE TRIGGER stock_reservation_guard BEFORE INSERT OR UPDATE ON public.stock_reservations
    FOR EACH ROW EXECUTE FUNCTION public.guard_stock_reservation();
CREATE TRIGGER stock_movements_append_only BEFORE UPDATE OR DELETE ON public.stock_movements
    FOR EACH ROW EXECUTE FUNCTION public.prevent_event_mutation();
CREATE TRIGGER order_events_append_only BEFORE UPDATE OR DELETE ON public.order_events
    FOR EACH ROW EXECUTE FUNCTION public.prevent_event_mutation();
CREATE TRIGGER audit_events_append_only BEFORE UPDATE OR DELETE ON public.audit_events
    FOR EACH ROW EXECUTE FUNCTION public.prevent_event_mutation();
CREATE TRIGGER order_event_logger AFTER INSERT OR UPDATE ON public.orders
    FOR EACH ROW EXECUTE FUNCTION public.log_order_event();

CREATE TRIGGER audit_store_settings AFTER INSERT OR UPDATE OR DELETE ON public.store_settings
    FOR EACH ROW EXECUTE FUNCTION public.write_audit_event();
CREATE TRIGGER audit_employees AFTER INSERT OR UPDATE OR DELETE ON public.employees
    FOR EACH ROW EXECUTE FUNCTION public.write_audit_event();
CREATE TRIGGER audit_customers AFTER INSERT OR UPDATE OR DELETE ON public.customers
    FOR EACH ROW EXECUTE FUNCTION public.write_audit_event();
CREATE TRIGGER audit_customer_contacts AFTER INSERT OR UPDATE OR DELETE ON public.customer_contacts
    FOR EACH ROW EXECUTE FUNCTION public.write_audit_event();
CREATE TRIGGER audit_customer_addresses AFTER INSERT OR UPDATE OR DELETE ON public.customer_addresses
    FOR EACH ROW EXECUTE FUNCTION public.write_audit_event();
CREATE TRIGGER audit_conversations AFTER INSERT OR UPDATE OR DELETE ON public.conversations
    FOR EACH ROW EXECUTE FUNCTION public.write_audit_event();
CREATE TRIGGER audit_customer_requests AFTER INSERT OR UPDATE OR DELETE ON public.customer_requests
    FOR EACH ROW EXECUTE FUNCTION public.write_audit_event();
CREATE TRIGGER audit_products AFTER INSERT OR UPDATE OR DELETE ON public.products
    FOR EACH ROW EXECUTE FUNCTION public.write_audit_event();
CREATE TRIGGER audit_orders AFTER INSERT OR UPDATE OR DELETE ON public.orders
    FOR EACH ROW EXECUTE FUNCTION public.write_audit_event();
CREATE TRIGGER audit_order_items AFTER INSERT OR UPDATE OR DELETE ON public.order_items
    FOR EACH ROW EXECUTE FUNCTION public.write_audit_event();
CREATE TRIGGER audit_stock_movements AFTER INSERT OR UPDATE OR DELETE ON public.stock_movements
    FOR EACH ROW EXECUTE FUNCTION public.write_audit_event();
CREATE TRIGGER audit_stock_reservations AFTER INSERT OR UPDATE OR DELETE ON public.stock_reservations
    FOR EACH ROW EXECUTE FUNCTION public.write_audit_event();
CREATE TRIGGER audit_delivery_agents AFTER INSERT OR UPDATE OR DELETE ON public.delivery_agents
    FOR EACH ROW EXECUTE FUNCTION public.write_audit_event();
CREATE TRIGGER audit_delivery_attempts AFTER INSERT OR UPDATE OR DELETE ON public.delivery_attempts
    FOR EACH ROW EXECUTE FUNCTION public.write_audit_event();
CREATE TRIGGER audit_tasks AFTER INSERT OR UPDATE OR DELETE ON public.tasks
    FOR EACH ROW EXECUTE FUNCTION public.write_audit_event();
CREATE TRIGGER audit_activities AFTER INSERT OR UPDATE OR DELETE ON public.activities
    FOR EACH ROW EXECUTE FUNCTION public.write_audit_event();
CREATE TRIGGER audit_integration_events AFTER INSERT OR UPDATE OR DELETE ON public.integration_events
    FOR EACH ROW EXECUTE FUNCTION public.write_audit_event();

CREATE VIEW public.inventory_availability WITH (security_invoker = true) AS
SELECT
    p.id AS product_id,
    p.name AS product_name,
    p.unit_code,
    COALESCE(m.on_hand, 0)::numeric(14,3) AS on_hand,
    COALESCE(r.reserved, 0)::numeric(14,3) AS reserved,
    (COALESCE(m.on_hand, 0) - COALESCE(r.reserved, 0))::numeric(14,3) AS available
FROM public.products AS p
LEFT JOIN LATERAL (
    SELECT SUM(sm.quantity_delta) AS on_hand
    FROM public.stock_movements AS sm WHERE sm.product_id = p.id
) AS m ON true
LEFT JOIN LATERAL (
    SELECT SUM(sr.quantity) AS reserved
    FROM public.stock_reservations AS sr
    WHERE sr.product_id = p.id AND sr.status = 'active'
) AS r ON true;

CREATE VIEW public.order_totals WITH (security_invoker = true) AS
SELECT
    o.id AS order_id,
    o.order_number,
    o.currency_code,
    COALESCE(i.subtotal, 0)::numeric(14,2) AS subtotal,
    o.delivery_fee,
    (COALESCE(i.subtotal, 0) + o.delivery_fee)::numeric(14,2) AS total_amount
FROM public.orders AS o
LEFT JOIN LATERAL (
    SELECT SUM(oi.line_total) AS subtotal
    FROM public.order_items AS oi WHERE oi.order_id = o.id
) AS i ON true;

REVOKE ALL ON FUNCTION public.current_employee_id() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.require_active_owner_employee_id() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.write_audit_event() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.guard_order_status_transition() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.guard_order_confirmation() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.guard_order_item_mutation() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.prevent_event_mutation() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.guard_stock_movement() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.guard_stock_reservation() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.log_order_event() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.set_updated_at() FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.submit_order_for_confirmation(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.confirm_order(uuid, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.advance_order_fulfillment(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.start_delivery_attempt(uuid, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.mark_delivery_failed(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.complete_delivery(uuid, numeric, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.cancel_order(uuid, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.record_stock_adjustment(uuid, numeric, text) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.submit_order_for_confirmation(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.confirm_order(uuid, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.advance_order_fulfillment(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.start_delivery_attempt(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.mark_delivery_failed(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.complete_delivery(uuid, numeric, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.cancel_order(uuid, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.record_stock_adjustment(uuid, numeric, text) TO authenticated;

COMMIT;
