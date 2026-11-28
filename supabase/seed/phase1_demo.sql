-- NEXUS Retail CRM V1 — synthetic demo seed
-- Run only after both Phase 1 migrations, in a Development/demo project.
-- Re-runnable: stable IDs and pre-insert checks avoid duplicate business effects.
BEGIN;

DO $$
BEGIN
    IF (SELECT currency_code FROM public.store_settings WHERE id = true) <> 'EGP' THEN
        RAISE EXCEPTION 'This synthetic seed uses EGP placeholder prices. Update the seed for the configured demo currency before running it.';
    END IF;
END;
$$;

INSERT INTO public.employees (id, auth_user_id, display_name, role, is_active)
VALUES ('10000000-0000-4000-8000-000000000001', NULL, 'Demo Owner', 'owner', true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.customers (id, display_name, notes)
VALUES
    ('20000000-0000-4000-8000-000000000001', 'Demo Customer 01', 'Synthetic demo customer.'),
    ('20000000-0000-4000-8000-000000000002', 'Demo Customer 02', 'Synthetic demo customer.'),
    ('20000000-0000-4000-8000-000000000003', 'Demo Customer 03', 'Synthetic demo customer.'),
    ('20000000-0000-4000-8000-000000000004', 'Demo Customer 04', 'Synthetic demo customer.')
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.customer_contacts (
    id, customer_id, channel, contact_value, normalized_value, is_primary, is_verified
)
VALUES
    ('22000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000001', 'email', 'customer01@example.test', 'customer01@example.test', true, false),
    ('22000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000002', 'email', 'customer02@example.test', 'customer02@example.test', true, false),
    ('22000000-0000-4000-8000-000000000003', '20000000-0000-4000-8000-000000000003', 'email', 'customer03@example.test', 'customer03@example.test', true, false),
    ('22000000-0000-4000-8000-000000000004', '20000000-0000-4000-8000-000000000004', 'email', 'customer04@example.test', 'customer04@example.test', true, false)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.customer_addresses (
    id, customer_id, label, recipient_name, contact_phone, address_line, area, city, delivery_instructions, is_default
)
VALUES
    ('23000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000001', 'Demo home', 'Demo Customer 01', NULL, 'Synthetic address 01', 'Demo area', 'Demo City', 'Demo only; not a real delivery address.', true),
    ('23000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000002', 'Demo home', 'Demo Customer 02', NULL, 'Synthetic address 02', 'Demo area', 'Demo City', 'Demo only; not a real delivery address.', true),
    ('23000000-0000-4000-8000-000000000003', '20000000-0000-4000-8000-000000000003', 'Demo home', 'Demo Customer 03', NULL, 'Synthetic address 03', 'Demo area', 'Demo City', 'Demo only; not a real delivery address.', true),
    ('23000000-0000-4000-8000-000000000004', '20000000-0000-4000-8000-000000000004', 'Demo home', 'Demo Customer 04', NULL, 'Synthetic address 04', 'Demo area', 'Demo City', 'Demo only; not a real delivery address.', true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.conversations (
    id, customer_id, channel, provider, external_account_id, external_inbox_id,
    external_conversation_id, status, last_message_at
)
VALUES
    ('30000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000001', 'facebook', 'demo', 'SYNTHETIC', 'SYNTHETIC-FB', 'SYNTHETIC-FB-001', 'resolved', '2026-11-20 08:15:00+00'),
    ('30000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000002', 'telegram', 'demo', 'SYNTHETIC', 'SYNTHETIC-TG', 'SYNTHETIC-TG-001', 'open', '2026-11-21 09:00:00+00'),
    ('30000000-0000-4000-8000-000000000003', '20000000-0000-4000-8000-000000000003', 'manual', 'demo', 'SYNTHETIC', 'SYNTHETIC-MANUAL', 'SYNTHETIC-MANUAL-001', 'open', '2026-11-21 10:00:00+00')
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.customer_requests (
    id, customer_id, conversation_id, request_type, status, subject, notes, assigned_employee_id, created_at
)
VALUES
    ('40000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000001', '30000000-0000-4000-8000-000000000001', 'purchase', 'converted_to_order', 'Synthetic delivered demo order', 'Synthetic request; no live message.', '10000000-0000-4000-8000-000000000001', '2026-11-20 08:00:00+00'),
    ('40000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000002', '30000000-0000-4000-8000-000000000002', 'purchase', 'converted_to_order', 'Synthetic confirmed order', 'Synthetic request; no live message.', '10000000-0000-4000-8000-000000000001', '2026-11-21 09:00:00+00'),
    ('40000000-0000-4000-8000-000000000003', '20000000-0000-4000-8000-000000000003', '30000000-0000-4000-8000-000000000003', 'purchase', 'in_progress', 'Synthetic order awaiting confirmation', 'Waiting for demo customer approval.', '10000000-0000-4000-8000-000000000001', '2026-11-21 10:00:00+00')
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.products (id, sku, barcode, name, category, unit_code, unit_price, description)
VALUES
    ('50000000-0000-4000-8000-000000000001', 'DEMO-RICE', NULL, 'Demo Rice', 'Pantry', 'kg', 40.00, 'Synthetic demo product.'),
    ('50000000-0000-4000-8000-000000000002', 'DEMO-MILK', NULL, 'Demo Milk 1L', 'Dairy', 'piece', 30.00, 'Synthetic demo product.'),
    ('50000000-0000-4000-8000-000000000003', 'DEMO-TOMATO', NULL, 'Demo Tomatoes', 'Produce', 'kg', 20.00, 'Synthetic demo product.'),
    ('50000000-0000-4000-8000-000000000004', 'DEMO-PASTA', NULL, 'Demo Pasta 500g', 'Pantry', 'pack', 18.00, 'Synthetic demo product.'),
    ('50000000-0000-4000-8000-000000000005', 'DEMO-OIL', NULL, 'Demo Cooking Oil 1L', 'Pantry', 'piece', 65.00, 'Synthetic demo product.'),
    ('50000000-0000-4000-8000-000000000006', 'DEMO-APPLE', NULL, 'Demo Apples', 'Produce', 'kg', 55.00, 'Synthetic demo product.')
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.delivery_agents (id, display_name, contact_phone, is_active)
VALUES ('60000000-0000-4000-8000-000000000001', 'Demo Delivery Agent 01', NULL, true)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.orders (
    id, customer_id, request_id, status, currency_code, delivery_fee,
    delivery_recipient, delivery_address_line, delivery_area, delivery_city,
    delivery_instructions, created_by_employee_id, created_at
)
VALUES
    ('70000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000001', '40000000-0000-4000-8000-000000000001', 'draft', 'EGP', 15.00, 'Demo Customer 01', 'Synthetic address 01', 'Demo area', 'Demo City', 'Demo only.', '10000000-0000-4000-8000-000000000001', '2026-11-20 08:00:00+00'),
    ('70000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000002', '40000000-0000-4000-8000-000000000002', 'draft', 'EGP', 0.00, 'Demo Customer 02', 'Synthetic address 02', 'Demo area', 'Demo City', 'Demo only.', '10000000-0000-4000-8000-000000000001', '2026-11-21 09:00:00+00'),
    ('70000000-0000-4000-8000-000000000003', '20000000-0000-4000-8000-000000000003', '40000000-0000-4000-8000-000000000003', 'draft', 'EGP', 10.00, 'Demo Customer 03', 'Synthetic address 03', 'Demo area', 'Demo City', 'Demo only.', '10000000-0000-4000-8000-000000000001', '2026-11-21 10:00:00+00')
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.order_items (id, order_id, product_id, product_name_snapshot, unit_code_snapshot, quantity, unit_price)
VALUES
    ('71000000-0000-4000-8000-000000000001', '70000000-0000-4000-8000-000000000001', '50000000-0000-4000-8000-000000000001', 'Demo Rice', 'kg', 2.000, 40.00),
    ('71000000-0000-4000-8000-000000000002', '70000000-0000-4000-8000-000000000001', '50000000-0000-4000-8000-000000000002', 'Demo Milk 1L', 'piece', 1.000, 30.00),
    ('71000000-0000-4000-8000-000000000003', '70000000-0000-4000-8000-000000000002', '50000000-0000-4000-8000-000000000002', 'Demo Milk 1L', 'piece', 2.000, 30.00),
    ('71000000-0000-4000-8000-000000000004', '70000000-0000-4000-8000-000000000002', '50000000-0000-4000-8000-000000000003', 'Demo Tomatoes', 'kg', 1.500, 20.00),
    ('71000000-0000-4000-8000-000000000005', '70000000-0000-4000-8000-000000000003', '50000000-0000-4000-8000-000000000001', 'Demo Rice', 'kg', 1.000, 40.00)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.stock_movements (id, product_id, movement_type, quantity_delta, reason, created_by_employee_id, created_at)
SELECT v.id, v.product_id, 'opening', v.quantity, 'Synthetic demo opening stock.', '10000000-0000-4000-8000-000000000001', '2026-11-20 07:30:00+00'
FROM (VALUES
    ('72000000-0000-4000-8000-000000000001'::uuid, '50000000-0000-4000-8000-000000000001'::uuid, 20.000::numeric),
    ('72000000-0000-4000-8000-000000000002'::uuid, '50000000-0000-4000-8000-000000000002'::uuid, 10.000::numeric),
    ('72000000-0000-4000-8000-000000000003'::uuid, '50000000-0000-4000-8000-000000000003'::uuid, 10.000::numeric),
    ('72000000-0000-4000-8000-000000000004'::uuid, '50000000-0000-4000-8000-000000000004'::uuid, 20.000::numeric),
    ('72000000-0000-4000-8000-000000000005'::uuid, '50000000-0000-4000-8000-000000000005'::uuid, 15.000::numeric),
    ('72000000-0000-4000-8000-000000000006'::uuid, '50000000-0000-4000-8000-000000000006'::uuid, 12.000::numeric)
) AS v(id, product_id, quantity)
WHERE NOT EXISTS (SELECT 1 FROM public.stock_movements AS existing WHERE existing.id = v.id);

INSERT INTO public.tasks (id, title, description, status, priority, due_at, customer_id, request_id, order_id, assigned_employee_id)
VALUES
    ('75000000-0000-4000-8000-000000000001', 'Follow up on demo order approval', 'Synthetic task; no customer message is sent.', 'pending', 'normal', '2026-11-22 12:00:00+00', '20000000-0000-4000-8000-000000000003', '40000000-0000-4000-8000-000000000003', '70000000-0000-4000-8000-000000000003', '10000000-0000-4000-8000-000000000001'),
    ('75000000-0000-4000-8000-000000000002', 'Review synthetic stock count', 'Synthetic inventory follow-up.', 'in_progress', 'low', '2026-11-23 12:00:00+00', NULL, NULL, NULL, '10000000-0000-4000-8000-000000000001')
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.activities (id, customer_id, request_id, order_id, activity_type, summary, details, occurred_at, actor_employee_id)
VALUES
    ('76000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000001', '40000000-0000-4000-8000-000000000001', '70000000-0000-4000-8000-000000000001', 'note', 'Synthetic order delivered.', 'Demo activity only.', '2026-11-20 10:00:00+00', '10000000-0000-4000-8000-000000000001'),
    ('76000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000002', '40000000-0000-4000-8000-000000000002', '70000000-0000-4000-8000-000000000002', 'note', 'Synthetic order confirmed and stock reserved.', 'Demo activity only.', '2026-11-21 09:30:00+00', '10000000-0000-4000-8000-000000000001'),
    ('76000000-0000-4000-8000-000000000003', '20000000-0000-4000-8000-000000000003', '40000000-0000-4000-8000-000000000003', '70000000-0000-4000-8000-000000000003', 'note', 'Synthetic order awaits customer approval.', 'Demo activity only; no live conversation.', '2026-11-21 10:30:00+00', '10000000-0000-4000-8000-000000000001')
ON CONFLICT (id) DO NOTHING;

-- Establish synthetic stock reservations and order lifecycle through the same guards used by the app.
UPDATE public.orders
SET status = 'awaiting_customer_confirmation', submitted_at = created_at
WHERE id = '70000000-0000-4000-8000-000000000001'
  AND status = 'draft';

INSERT INTO public.stock_reservations (id, order_item_id, product_id, quantity, status, created_by_employee_id)
SELECT v.id, v.order_item_id, v.product_id, v.quantity, 'active', '10000000-0000-4000-8000-000000000001'
FROM (VALUES
    ('73000000-0000-4000-8000-000000000001'::uuid, '71000000-0000-4000-8000-000000000001'::uuid, '50000000-0000-4000-8000-000000000001'::uuid, 2.000::numeric),
    ('73000000-0000-4000-8000-000000000002'::uuid, '71000000-0000-4000-8000-000000000002'::uuid, '50000000-0000-4000-8000-000000000002'::uuid, 1.000::numeric)
) AS v(id, order_item_id, product_id, quantity)
WHERE NOT EXISTS (SELECT 1 FROM public.stock_reservations AS existing WHERE existing.order_item_id = v.order_item_id);

UPDATE public.orders
SET status = 'confirmed', customer_approved_at = '2026-11-20 08:10:00+00',
    customer_approval_channel = 'facebook', confirmed_at = '2026-11-20 08:10:00+00',
    confirmed_by_employee_id = '10000000-0000-4000-8000-000000000001'
WHERE id = '70000000-0000-4000-8000-000000000001'
  AND status = 'awaiting_customer_confirmation';
UPDATE public.orders SET status = 'picking' WHERE id = '70000000-0000-4000-8000-000000000001' AND status = 'confirmed';
UPDATE public.orders SET status = 'packed' WHERE id = '70000000-0000-4000-8000-000000000001' AND status = 'picking';
UPDATE public.orders SET status = 'ready_for_delivery' WHERE id = '70000000-0000-4000-8000-000000000001' AND status = 'packed';

INSERT INTO public.delivery_attempts (id, order_id, attempt_number, delivery_agent_id, status)
SELECT '74000000-0000-4000-8000-000000000001',
       '70000000-0000-4000-8000-000000000001',
       1,
       '60000000-0000-4000-8000-000000000001',
       'out_for_delivery'
WHERE NOT EXISTS (
    SELECT 1 FROM public.delivery_attempts
    WHERE order_id = '70000000-0000-4000-8000-000000000001' AND attempt_number = 1
);
UPDATE public.orders
SET status = 'out_for_delivery'
WHERE id = '70000000-0000-4000-8000-000000000001' AND status = 'ready_for_delivery';

UPDATE public.stock_reservations AS sr
SET status = 'consumed', resolved_at = '2026-11-20 09:30:00+00'
FROM public.order_items AS oi
WHERE sr.order_item_id = oi.id
  AND oi.order_id = '70000000-0000-4000-8000-000000000001'
  AND sr.status = 'active';

INSERT INTO public.stock_movements (id, product_id, movement_type, quantity_delta, reason, order_id, created_by_employee_id, created_at)
SELECT v.id, v.product_id, 'delivery', v.quantity_delta, 'Synthetic demo delivery.', '70000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000001', '2026-11-20 09:30:00+00'
FROM (VALUES
    ('72000000-0000-4000-8000-000000000011'::uuid, '50000000-0000-4000-8000-000000000001'::uuid, -2.000::numeric),
    ('72000000-0000-4000-8000-000000000012'::uuid, '50000000-0000-4000-8000-000000000002'::uuid, -1.000::numeric)
) AS v(id, product_id, quantity_delta)
WHERE NOT EXISTS (SELECT 1 FROM public.stock_movements AS existing WHERE existing.id = v.id);

UPDATE public.delivery_attempts
SET status = 'delivered', delivered_at = '2026-11-20 09:30:00+00', cash_collected = 125.00,
    cash_collection_note = 'Synthetic demo payment.'
WHERE id = '74000000-0000-4000-8000-000000000001'
  AND status = 'out_for_delivery';
UPDATE public.orders SET status = 'delivered' WHERE id = '70000000-0000-4000-8000-000000000001' AND status = 'out_for_delivery';

UPDATE public.orders
SET status = 'awaiting_customer_confirmation', submitted_at = created_at
WHERE id = '70000000-0000-4000-8000-000000000002' AND status = 'draft';
INSERT INTO public.stock_reservations (id, order_item_id, product_id, quantity, status, created_by_employee_id)
SELECT v.id, v.order_item_id, v.product_id, v.quantity, 'active', '10000000-0000-4000-8000-000000000001'
FROM (VALUES
    ('73000000-0000-4000-8000-000000000003'::uuid, '71000000-0000-4000-8000-000000000003'::uuid, '50000000-0000-4000-8000-000000000002'::uuid, 2.000::numeric),
    ('73000000-0000-4000-8000-000000000004'::uuid, '71000000-0000-4000-8000-000000000004'::uuid, '50000000-0000-4000-8000-000000000003'::uuid, 1.500::numeric)
) AS v(id, order_item_id, product_id, quantity)
WHERE NOT EXISTS (SELECT 1 FROM public.stock_reservations AS existing WHERE existing.order_item_id = v.order_item_id);
UPDATE public.orders
SET status = 'confirmed', customer_approved_at = '2026-11-21 09:20:00+00',
    customer_approval_channel = 'telegram', confirmed_at = '2026-11-21 09:20:00+00',
    confirmed_by_employee_id = '10000000-0000-4000-8000-000000000001'
WHERE id = '70000000-0000-4000-8000-000000000002'
  AND status = 'awaiting_customer_confirmation';

UPDATE public.orders
SET status = 'awaiting_customer_confirmation', submitted_at = created_at
WHERE id = '70000000-0000-4000-8000-000000000003' AND status = 'draft';

INSERT INTO public.integration_events (
    id, provider, external_account_id, external_event_id, event_type, direction,
    payload_hash, status, attempt_count, sanitized_metadata, processed_at
)
SELECT '77000000-0000-4000-8000-000000000001', 'demo', 'synthetic-demo',
       'synthetic-event-001', 'demo.request.created', 'inbound',
       NULL, 'processed', 1, '{"synthetic": true}'::jsonb, '2026-11-21 10:00:00+00'
WHERE NOT EXISTS (
    SELECT 1 FROM public.integration_events
    WHERE provider = 'demo' AND external_account_id = 'synthetic-demo' AND external_event_id = 'synthetic-event-001'
);

COMMIT;
