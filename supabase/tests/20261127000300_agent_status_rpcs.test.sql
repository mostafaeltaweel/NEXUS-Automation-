BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(11);

INSERT INTO auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
                        raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
VALUES
  ('11000000-0000-4000-8000-000000000001', 'authenticated', 'authenticated', 'agent-one@example.test', '', now(), '{}', '{}', now(), now()),
  ('11000000-0000-4000-8000-000000000002', 'authenticated', 'authenticated', 'agent-two@example.test', '', now(), '{}', '{}', now(), now()),
  ('11000000-0000-4000-8000-000000000003', 'authenticated', 'authenticated', 'support-two@example.test', '', now(), '{}', '{}', now(), now())
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.employees (id, auth_user_id, display_name, role)
VALUES
  ('21000000-0000-4000-8000-000000000001', '11000000-0000-4000-8000-000000000001', 'Assigned Agent', 'sales_agent'),
  ('21000000-0000-4000-8000-000000000002', '11000000-0000-4000-8000-000000000002', 'Other Agent', 'sales_agent'),
  ('21000000-0000-4000-8000-000000000003', '11000000-0000-4000-8000-000000000003', 'Support', 'support_agent');

INSERT INTO public.tasks (id, title, status, assigned_employee_id)
VALUES
  ('31000000-0000-4000-8000-000000000001', 'Assigned task', 'pending', '21000000-0000-4000-8000-000000000001'),
  ('31000000-0000-4000-8000-000000000002', 'Peer task', 'pending', '21000000-0000-4000-8000-000000000002');
INSERT INTO public.customers (id, display_name)
VALUES ('32000000-0000-4000-8000-000000000001', 'Synthetic status test customer');
INSERT INTO public.customer_requests (id, customer_id, request_type, status, assigned_employee_id)
VALUES ('41000000-0000-4000-8000-000000000001', '32000000-0000-4000-8000-000000000001', 'inquiry', 'new', '21000000-0000-4000-8000-000000000001');

SELECT set_config('request.jwt.claim.sub', '11000000-0000-4000-8000-000000000001', true);
SELECT set_config('request.jwt.claims', '{"sub":"11000000-0000-4000-8000-000000000001","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

SELECT lives_ok($$SELECT public.update_assigned_task_status('31000000-0000-4000-8000-000000000001', 'in_progress', (SELECT updated_at FROM public.tasks WHERE id = '31000000-0000-4000-8000-000000000001'))$$, 'Agent changes an assigned task status through RPC');
SELECT is((SELECT status FROM public.tasks WHERE id = '31000000-0000-4000-8000-000000000001'), 'in_progress', 'Task RPC changes only the allowed status');
RESET ROLE;
SELECT is((SELECT actor_type FROM public.audit_events WHERE entity_type = 'tasks' AND entity_id = '31000000-0000-4000-8000-000000000001' ORDER BY id DESC LIMIT 1), 'employee', 'Agent status change is audited as the employee');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.update_assigned_task_status('31000000-0000-4000-8000-000000000002', 'in_progress', (SELECT updated_at FROM public.tasks WHERE id = '31000000-0000-4000-8000-000000000002'))$$, '42501', NULL, 'Agent cannot update a task assigned to another employee');
SELECT throws_ok($$SELECT public.update_assigned_task_status('31000000-0000-4000-8000-000000000001', 'cancelled', (SELECT updated_at FROM public.tasks WHERE id = '31000000-0000-4000-8000-000000000001'))$$, '23514', NULL, 'Agent cannot use an Owner-only task state');
SELECT lives_ok($$UPDATE public.tasks SET title = 'Changed outside RPC' WHERE id = '31000000-0000-4000-8000-000000000001'$$, 'Agent cannot alter task columns directly');
SELECT is((SELECT title FROM public.tasks WHERE id = '31000000-0000-4000-8000-000000000001'), 'Assigned task', 'Agent cannot alter any task column outside status RPC');
SELECT lives_ok($$SELECT public.update_assigned_request_status('41000000-0000-4000-8000-000000000001', 'in_progress', (SELECT updated_at FROM public.customer_requests WHERE id = '41000000-0000-4000-8000-000000000001'))$$, 'Agent starts an assigned request');
SELECT throws_ok($$SELECT public.update_assigned_request_status('41000000-0000-4000-8000-000000000001', 'resolved', (SELECT updated_at FROM public.customer_requests WHERE id = '41000000-0000-4000-8000-000000000001'))$$, '23514', NULL, 'Agent cannot use Owner-only request resolution');
SELECT throws_ok($$SELECT public.update_assigned_request_status('41000000-0000-4000-8000-000000000001', 'in_progress', TIMESTAMPTZ '2000-01-01 00:00:00+00')$$, '40001', NULL, 'A stale updated_at value is rejected');

RESET ROLE;
SELECT set_config('request.jwt.claim.sub', '11000000-0000-4000-8000-000000000003', true);
SELECT set_config('request.jwt.claims', '{"sub":"11000000-0000-4000-8000-000000000003","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.update_assigned_task_status('31000000-0000-4000-8000-000000000001', 'completed', (SELECT updated_at FROM public.tasks WHERE id = '31000000-0000-4000-8000-000000000001'))$$, '42501', NULL, 'Support cannot use the Agent status RPC');

RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
