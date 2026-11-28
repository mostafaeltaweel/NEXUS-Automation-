-- First limited non-Owner write path: assigned Agent status changes only.
BEGIN;

CREATE OR REPLACE FUNCTION public.update_assigned_task_status(
    p_task_id uuid,
    p_new_status text,
    p_expected_updated_at timestamptz
)
RETURNS timestamptz
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_employee_id uuid := public.current_employee_id();
    v_task public.tasks%ROWTYPE;
    v_updated_at timestamptz;
BEGIN
    IF v_employee_id IS NULL OR public.current_employee_role() <> 'sales_agent' THEN
        RAISE EXCEPTION 'An active Agent employee is required' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_task
    FROM public.tasks
    WHERE id = p_task_id AND assigned_employee_id = v_employee_id
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Assigned task not found' USING ERRCODE = '42501';
    END IF;
    IF v_task.updated_at IS DISTINCT FROM p_expected_updated_at THEN
        RAISE EXCEPTION 'The task changed; reload it before updating' USING ERRCODE = '40001';
    END IF;
    IF p_new_status IS NULL OR NOT (
        (v_task.status = 'pending' AND p_new_status = 'in_progress')
        OR (v_task.status = 'in_progress' AND p_new_status IN ('in_progress', 'completed'))
    ) THEN
        RAISE EXCEPTION 'This task status transition is not allowed for an Agent' USING ERRCODE = '23514';
    END IF;
    IF v_task.status = p_new_status THEN
        RETURN v_task.updated_at;
    END IF;
    UPDATE public.tasks
    SET status = p_new_status,
        completed_at = CASE WHEN p_new_status = 'completed' THEN now() ELSE NULL END
    WHERE id = p_task_id
    RETURNING updated_at INTO v_updated_at;
    RETURN v_updated_at;
END;
$$;

CREATE OR REPLACE FUNCTION public.update_assigned_request_status(
    p_request_id uuid,
    p_new_status text,
    p_expected_updated_at timestamptz
)
RETURNS timestamptz
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_employee_id uuid := public.current_employee_id();
    v_request public.customer_requests%ROWTYPE;
    v_updated_at timestamptz;
BEGIN
    IF v_employee_id IS NULL OR public.current_employee_role() <> 'sales_agent' THEN
        RAISE EXCEPTION 'An active Agent employee is required' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_request
    FROM public.customer_requests
    WHERE id = p_request_id AND assigned_employee_id = v_employee_id
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Assigned request not found' USING ERRCODE = '42501';
    END IF;
    IF v_request.updated_at IS DISTINCT FROM p_expected_updated_at THEN
        RAISE EXCEPTION 'The request changed; reload it before updating' USING ERRCODE = '40001';
    END IF;
    IF p_new_status IS NULL OR NOT (
        (v_request.status = 'new' AND p_new_status IN ('new', 'in_progress'))
        OR (v_request.status = 'in_progress' AND p_new_status IN ('in_progress', 'waiting_for_customer', 'waiting_for_stock'))
        OR (v_request.status IN ('waiting_for_customer', 'waiting_for_stock') AND p_new_status IN ('waiting_for_customer', 'waiting_for_stock', 'in_progress'))
    ) THEN
        RAISE EXCEPTION 'This request status transition is not allowed for an Agent' USING ERRCODE = '23514';
    END IF;
    IF v_request.status = p_new_status THEN
        RETURN v_request.updated_at;
    END IF;
    UPDATE public.customer_requests
    SET status = p_new_status
    WHERE id = p_request_id
    RETURNING updated_at INTO v_updated_at;
    RETURN v_updated_at;
END;
$$;

REVOKE ALL ON FUNCTION public.update_assigned_task_status(uuid, text, timestamptz) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.update_assigned_request_status(uuid, text, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_assigned_task_status(uuid, text, timestamptz) TO authenticated;
GRANT EXECUTE ON FUNCTION public.update_assigned_request_status(uuid, text, timestamptz) TO authenticated;

COMMIT;
