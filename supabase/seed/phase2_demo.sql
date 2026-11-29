-- NEXUS Phase 2 synthetic fixtures: one active inquiry and commission setup.
-- Run only in a Development/demo project after all migrations and phase1_demo.sql.
-- The Owner must be linked to Supabase Auth before calculating commissions through the app.
BEGIN;

DO $$
BEGIN
    PERFORM set_config('nexus.actor_type', 'system', true);
    PERFORM set_config('nexus.actor_source', '', true);
    PERFORM set_config('nexus.source_event_id', '', true);

    IF NOT EXISTS (
        SELECT 1 FROM public.store_settings
        WHERE id IS TRUE AND demo_mode IS TRUE
          AND currency_code = 'EGP' AND timezone = 'Africa/Cairo'
    ) THEN
        RAISE EXCEPTION 'Phase 2 demo seed requires the NEXUS Development/demo store configured for EGP and Africa/Cairo.';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM public.employees
        WHERE id = '10000000-0000-4000-8000-000000000001'
          AND role = 'owner' AND is_active
    ) THEN
        RAISE EXCEPTION 'Run phase1_demo.sql first; the synthetic Demo Owner profile is missing.';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM public.customers
        WHERE id = '20000000-0000-4000-8000-000000000004'
    ) THEN
        RAISE EXCEPTION 'Run phase1_demo.sql first; the synthetic fourth customer is missing.';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM public.orders
        WHERE id = '70000000-0000-4000-8000-000000000001'
          AND status = 'delivered'
          AND sales_employee_id = '10000000-0000-4000-8000-000000000001'
          AND currency_code = 'EGP'
    ) OR COALESCE((
        SELECT subtotal FROM public.order_totals
        WHERE order_id = '70000000-0000-4000-8000-000000000001'
    ), 0) <> 110.00 THEN
        RAISE EXCEPTION 'The delivered Phase 1 demo order is missing or differs from the expected EGP 110.00 subtotal.';
    END IF;
END;
$$;

INSERT INTO public.conversations (
    id, customer_id, channel, provider, external_account_id, external_inbox_id,
    external_conversation_id, status, last_message_at
)
VALUES (
    '30000000-0000-4000-8000-000000000004',
    '20000000-0000-4000-8000-000000000004',
    'facebook', 'demo', 'SYNTHETIC', 'SYNTHETIC-FB', 'SYNTHETIC-FB-004',
    'open', '2026-11-24 11:00:00+00'
)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.customer_requests (
    id, customer_id, conversation_id, request_type, status, subject, notes,
    assigned_employee_id, created_by_employee_id, created_via, source_event_id, created_at
)
VALUES (
    '40000000-0000-4000-8000-000000000004',
    '20000000-0000-4000-8000-000000000004',
    '30000000-0000-4000-8000-000000000004',
    'inquiry', 'new', 'Demo inquiry awaiting customer details',
    'Synthetic lead. Contact phone and requested products must be collected; no real message was sent.',
    '10000000-0000-4000-8000-000000000001',
    '10000000-0000-4000-8000-000000000001',
    'demo', NULL, '2026-11-24 11:00:00+00'
)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.commission_plans (
    id, name, currency_code, is_active, created_by_employee_id
)
VALUES (
    '80000000-0000-4000-8000-000000000001',
    'Demo Progressive Plan', 'EGP', true,
    '10000000-0000-4000-8000-000000000001'
)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.commission_plan_tiers (
    id, plan_id, tier_number, lower_sales, upper_sales, rate_percent
)
SELECT v.id, v.plan_id, v.tier_number, v.lower_sales, v.upper_sales, v.rate_percent
FROM (
    VALUES
        ('81000000-0000-4000-8000-000000000001'::uuid, '80000000-0000-4000-8000-000000000001'::uuid, 1, 0.00::numeric, 100.00::numeric, 2.0000::numeric),
        ('81000000-0000-4000-8000-000000000002'::uuid, '80000000-0000-4000-8000-000000000001'::uuid, 2, 100.00::numeric, NULL::numeric, 3.0000::numeric)
) AS v(id, plan_id, tier_number, lower_sales, upper_sales, rate_percent)
WHERE NOT EXISTS (
    SELECT 1 FROM public.commission_plan_tiers AS t
    WHERE t.plan_id = v.plan_id AND t.tier_number = v.tier_number
);

INSERT INTO public.employee_commission_plans (
    id, employee_id, plan_id, starts_on, ends_on, created_by_employee_id
)
SELECT
    '82000000-0000-4000-8000-000000000001'::uuid,
    '10000000-0000-4000-8000-000000000001'::uuid,
    '80000000-0000-4000-8000-000000000001'::uuid,
    '2026-11-01'::date,
    NULL::date,
    '10000000-0000-4000-8000-000000000001'::uuid
WHERE NOT EXISTS (
    SELECT 1 FROM public.employee_commission_plans AS ecp
    WHERE ecp.id = '82000000-0000-4000-8000-000000000001'::uuid
);

INSERT INTO public.commission_periods (
    id, period_start, period_end, timezone, currency_code, created_by_employee_id
)
VALUES (
    '83000000-0000-4000-8000-000000000001',
    '2026-11-01', '2026-12-01', 'Africa/Cairo', 'EGP',
    '10000000-0000-4000-8000-000000000001'
)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.sales_targets (
    id, period_id, employee_id, target_amount, created_by_employee_id
)
VALUES (
    '84000000-0000-4000-8000-000000000001',
    '83000000-0000-4000-8000-000000000001',
    '10000000-0000-4000-8000-000000000001', 100.00,
    '10000000-0000-4000-8000-000000000001'
)
ON CONFLICT (period_id, employee_id, metric) DO NOTHING;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM public.customer_requests
        WHERE id = '40000000-0000-4000-8000-000000000004'
          AND request_type = 'inquiry' AND status = 'new' AND created_via = 'demo'
    ) OR NOT EXISTS (
        SELECT 1 FROM public.sales_targets
        WHERE id = '84000000-0000-4000-8000-000000000001'
          AND target_amount = 100.00
    ) OR (
        SELECT count(*) FROM public.commission_plan_tiers
        WHERE plan_id = '80000000-0000-4000-8000-000000000001'
    ) <> 2 THEN
        RAISE EXCEPTION 'Phase 2 demo fixtures did not pass their post-insert checks.';
    END IF;
END;
$$;

COMMIT;
