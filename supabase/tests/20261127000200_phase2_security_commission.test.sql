BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(21);

INSERT INTO auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
                        raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
VALUES
  ('10000000-0000-4000-8000-000000000001', 'authenticated', 'authenticated', 'owner@example.test', '', now(), '{}', '{}', now(), now()),
  ('10000000-0000-4000-8000-000000000002', 'authenticated', 'authenticated', 'manager@example.test', '', now(), '{}', '{}', now(), now()),
  ('10000000-0000-4000-8000-000000000003', 'authenticated', 'authenticated', 'agent@example.test', '', now(), '{}', '{}', now(), now()),
  ('10000000-0000-4000-8000-000000000004', 'authenticated', 'authenticated', 'peer@example.test', '', now(), '{}', '{}', now(), now()),
  ('10000000-0000-4000-8000-000000000005', 'authenticated', 'authenticated', 'support@example.test', '', now(), '{}', '{}', now(), now())
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.employees (id, auth_user_id, display_name, role, manager_employee_id)
VALUES
  ('20000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000001', 'Demo Owner', 'owner', NULL),
  ('20000000-0000-4000-8000-000000000002', '10000000-0000-4000-8000-000000000002', 'Demo Manager', 'sales_manager', NULL),
  ('20000000-0000-4000-8000-000000000003', '10000000-0000-4000-8000-000000000003', 'Demo Agent', 'sales_agent', '20000000-0000-4000-8000-000000000002'),
  ('20000000-0000-4000-8000-000000000004', '10000000-0000-4000-8000-000000000004', 'Peer Agent', 'sales_agent', NULL),
  ('20000000-0000-4000-8000-000000000005', '10000000-0000-4000-8000-000000000005', 'Demo Support', 'support_agent', NULL);

INSERT INTO public.customers (id, display_name, created_by_employee_id)
VALUES
  ('30000000-0000-4000-8000-000000000001', 'Assigned Demo Customer', '20000000-0000-4000-8000-000000000003'),
  ('30000000-0000-4000-8000-000000000002', 'Peer Demo Customer', '20000000-0000-4000-8000-000000000004');

INSERT INTO public.customer_requests (id, customer_id, request_type, status, assigned_employee_id)
VALUES
  ('40000000-0000-4000-8000-000000000001', '30000000-0000-4000-8000-000000000001', 'inquiry', 'new', '20000000-0000-4000-8000-000000000003'),
  ('40000000-0000-4000-8000-000000000002', '30000000-0000-4000-8000-000000000002', 'inquiry', 'new', '20000000-0000-4000-8000-000000000004'),
  ('40000000-0000-4000-8000-000000000003', '30000000-0000-4000-8000-000000000001', 'purchase', 'new', '20000000-0000-4000-8000-000000000005');

SELECT throws_ok($$UPDATE public.employees SET manager_employee_id = '20000000-0000-4000-8000-000000000003' WHERE id = '20000000-0000-4000-8000-000000000002'$$, '23514', NULL, 'Reporting hierarchy rejects a cycle');

INSERT INTO public.commission_periods (id, period_start, period_end, timezone, currency_code, created_by_employee_id)
VALUES ('50000000-0000-4000-8000-000000000001', DATE '2026-11-01', DATE '2026-12-01', 'Africa/Cairo', 'EGP', '20000000-0000-4000-8000-000000000001');
INSERT INTO public.sales_targets (period_id, employee_id, target_amount, created_by_employee_id)
VALUES ('50000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000003', 1000.00, '20000000-0000-4000-8000-000000000001');

INSERT INTO public.commission_plans (id, name, currency_code, created_by_employee_id)
VALUES ('51000000-0000-4000-8000-000000000001', 'Synthetic progressive plan', 'EGP', '20000000-0000-4000-8000-000000000001');
INSERT INTO public.commission_plan_tiers (plan_id, tier_number, lower_sales, upper_sales, rate_percent)
VALUES ('51000000-0000-4000-8000-000000000001', 1, 0, 1000, 5.0000);
INSERT INTO public.employee_commission_plans (employee_id, plan_id, starts_on, created_by_employee_id)
VALUES ('20000000-0000-4000-8000-000000000003', '51000000-0000-4000-8000-000000000001', DATE '2026-01-01', '20000000-0000-4000-8000-000000000001');

INSERT INTO public.orders (id, customer_id, request_id, status, currency_code, created_by_employee_id)
VALUES ('61000000-0000-4000-8000-000000000001', '30000000-0000-4000-8000-000000000001', '40000000-0000-4000-8000-000000000001', 'draft', 'EGP', '20000000-0000-4000-8000-000000000001');
INSERT INTO public.commission_entries (
  id, period_id, order_id, employee_id, plan_id, entry_type, currency_code, sales_base,
  commission_amount, rate_snapshot_percent, created_by_employee_id
)
VALUES (
  '52000000-0000-4000-8000-000000000001', '50000000-0000-4000-8000-000000000001',
  '61000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000003',
  '51000000-0000-4000-8000-000000000001', 'sale', 'EGP', 100.00, 5.00, 5.0000,
  '20000000-0000-4000-8000-000000000001'
);

SELECT set_config('request.jwt.claim.sub', '10000000-0000-4000-8000-000000000003', true);
SELECT set_config('request.jwt.claims', '{"sub":"10000000-0000-4000-8000-000000000003","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

SELECT is((SELECT count(*)::integer FROM public.customer_requests), 1, 'Agent reads only requests assigned to self');
SELECT is((SELECT count(*)::integer FROM public.customers), 1, 'Agent reads only customers linked to assigned work');
SELECT is((SELECT count(*)::integer FROM public.sales_targets), 1, 'Agent reads own target');
SELECT is((SELECT count(*)::integer FROM public.sales_targets WHERE employee_id = '20000000-0000-4000-8000-000000000004'), 0, 'Agent cannot read a peer target');
SELECT is((SELECT count(*)::integer FROM public.commission_entries), 1, 'Agent reads own commission entries');
SELECT is((SELECT count(*)::integer FROM public.commission_plans), 1, 'Agent reads the plan assigned to self');
SELECT is((SELECT count(*)::integer FROM public.commission_entries WHERE employee_id = '20000000-0000-4000-8000-000000000004'), 0, 'Agent cannot read a peer commission entry');
SELECT ok((SELECT relrowsecurity FROM pg_class WHERE oid = 'public.commission_entries'::regclass), 'Commission entries have RLS enabled');
SELECT ok((SELECT reloptions @> ARRAY['security_invoker=true'] FROM pg_class WHERE oid = 'public.v_commission_statement'::regclass), 'Commission statement view uses security_invoker');
SELECT throws_ok($$INSERT INTO public.sales_targets (period_id, employee_id, target_amount) VALUES ('50000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000003', 2000.00)$$, '42501', NULL, 'Agent cannot overwrite an existing target');
SELECT lives_ok($$UPDATE public.employees SET role = 'owner' WHERE id = '20000000-0000-4000-8000-000000000003'$$, 'Agent cannot promote self through direct table access');
SELECT is((SELECT role FROM public.employees WHERE id = '20000000-0000-4000-8000-000000000003'), 'sales_agent', 'Agent role remains unchanged after the denied update');

RESET ROLE;
SELECT set_config('request.jwt.claim.sub', '10000000-0000-4000-8000-000000000002', true);
SELECT set_config('request.jwt.claims', '{"sub":"10000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::integer FROM public.customer_requests), 1, 'Manager reads assigned direct-report requests');
SELECT is((SELECT count(*)::integer FROM public.sales_targets), 1, 'Manager reads direct-report targets');
SELECT is((SELECT count(*)::integer FROM public.sales_targets WHERE employee_id = '20000000-0000-4000-8000-000000000004'), 0, 'Manager cannot read another team target');
SELECT is((SELECT count(*)::integer FROM public.commission_entries), 1, 'Manager reads direct-report commission entries');

RESET ROLE;
SELECT set_config('request.jwt.claim.sub', '10000000-0000-4000-8000-000000000005', true);
SELECT set_config('request.jwt.claims', '{"sub":"10000000-0000-4000-8000-000000000005","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::integer FROM public.sales_targets), 0, 'Support has no targets access');
SELECT is((SELECT count(*)::integer FROM public.commission_plans), 0, 'Support has no commission-plan access');
SELECT is((SELECT count(*)::integer FROM public.commission_entries), 0, 'Support has no commission-entry access');
SELECT throws_ok($$INSERT INTO public.commission_plans (name, currency_code) VALUES ('Unauthorized', 'EGP')$$, '42501', NULL, 'Support cannot write commission plans');

RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
