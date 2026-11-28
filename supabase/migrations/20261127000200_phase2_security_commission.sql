-- NEXUS Phase 2: identity scopes, audit provenance, targets, and commission ledger.
-- Additive migration: Phase 1 migrations remain unchanged.
BEGIN;

-- The approved store timezone is Africa/Cairo. Commission periods keep their own
-- timezone snapshot so later settings changes cannot move already calculated sales.
UPDATE public.store_settings
SET timezone = 'Africa/Cairo', updated_at = now()
WHERE id = true;

ALTER TABLE public.employees
    ADD COLUMN manager_employee_id uuid NULL REFERENCES public.employees(id) ON DELETE SET NULL;
CREATE INDEX employees_manager_idx ON public.employees (manager_employee_id) WHERE manager_employee_id IS NOT NULL;

CREATE OR REPLACE FUNCTION public.guard_employee_reporting_cycle()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog, public
AS $$
BEGIN
    IF NEW.manager_employee_id IS NULL THEN
        RETURN NEW;
    END IF;
    IF NEW.manager_employee_id = NEW.id THEN
        RAISE EXCEPTION 'An employee cannot manage themselves' USING ERRCODE = '23514';
    END IF;

    -- Serialize hierarchy edits so concurrent assignments cannot create a cycle.
    PERFORM pg_advisory_xact_lock(hashtext('nexus_employee_reporting_cycle'));
    IF EXISTS (
        WITH RECURSIVE manager_chain(employee_id) AS (
            SELECT NEW.manager_employee_id
            UNION
            SELECT e.manager_employee_id
            FROM public.employees AS e
            JOIN manager_chain AS c ON c.employee_id = e.id
            WHERE e.manager_employee_id IS NOT NULL
        )
        SELECT 1 FROM manager_chain WHERE employee_id = NEW.id
    ) THEN
        RAISE EXCEPTION 'The manager assignment would create a reporting cycle' USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER employees_reporting_cycle_guard
BEFORE INSERT OR UPDATE OF manager_employee_id ON public.employees
FOR EACH ROW EXECUTE FUNCTION public.guard_employee_reporting_cycle();

ALTER TABLE public.customers
    ADD COLUMN created_via text NOT NULL DEFAULT 'manual'
        CHECK (created_via IN ('manual', 'appsmith', 'chatwoot', 'n8n', 'demo', 'system')),
    ADD COLUMN source_event_id uuid NULL REFERENCES public.integration_events(id) ON DELETE SET NULL;
ALTER TABLE public.customer_requests
    ADD COLUMN created_by_employee_id uuid NULL REFERENCES public.employees(id) ON DELETE SET NULL,
    ADD COLUMN created_via text NOT NULL DEFAULT 'manual'
        CHECK (created_via IN ('manual', 'appsmith', 'chatwoot', 'n8n', 'demo', 'system')),
    ADD COLUMN source_event_id uuid NULL REFERENCES public.integration_events(id) ON DELETE SET NULL;
UPDATE public.customers
SET created_via = 'demo'
WHERE notes LIKE 'Synthetic demo customer.%';
UPDATE public.customer_requests
SET created_via = 'demo', created_by_employee_id = assigned_employee_id
WHERE subject LIKE 'Synthetic %';

ALTER TABLE public.orders
    ADD COLUMN sales_employee_id uuid NULL REFERENCES public.employees(id) ON DELETE RESTRICT;
CREATE INDEX orders_sales_employee_recent_idx ON public.orders (sales_employee_id, created_at DESC)
WHERE sales_employee_id IS NOT NULL;
CREATE UNIQUE INDEX delivery_attempts_one_delivered_uq ON public.delivery_attempts (order_id)
WHERE status = 'delivered';

-- Preserve historical attribution where the linked request has an explicit assignee.
UPDATE public.orders AS o
SET sales_employee_id = r.assigned_employee_id
FROM public.customer_requests AS r
WHERE o.request_id = r.id
  AND o.sales_employee_id IS NULL
  AND r.assigned_employee_id IS NOT NULL;

CREATE OR REPLACE FUNCTION public.guard_order_sales_employee()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog, public
AS $$
BEGIN
    IF NEW.sales_employee_id IS NULL AND NEW.request_id IS NOT NULL THEN
        SELECT r.assigned_employee_id INTO NEW.sales_employee_id
        FROM public.customer_requests AS r WHERE r.id = NEW.request_id;
    END IF;

    IF TG_OP = 'UPDATE' AND OLD.confirmed_at IS NOT NULL
       AND NEW.sales_employee_id IS DISTINCT FROM OLD.sales_employee_id THEN
        RAISE EXCEPTION 'Sales attribution is immutable after customer confirmation' USING ERRCODE = '23514';
    END IF;

    IF NEW.status IN ('confirmed', 'picking', 'packed', 'ready_for_delivery', 'out_for_delivery', 'delivery_failed', 'delivered')
       AND NEW.sales_employee_id IS NULL THEN
        RAISE EXCEPTION 'Choose a salesperson before confirming the order' USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER orders_sales_employee_guard
BEFORE INSERT OR UPDATE OF request_id, sales_employee_id, status, confirmed_at ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.guard_order_sales_employee();

ALTER TABLE public.audit_events
    DROP CONSTRAINT audit_events_operation_check,
    ADD COLUMN actor_type text NOT NULL DEFAULT 'legacy'
        CHECK (actor_type IN ('employee', 'system', 'integration', 'legacy')),
    ADD COLUMN actor_source text NULL,
    ADD COLUMN source_event_id uuid NULL REFERENCES public.integration_events(id) ON DELETE SET NULL,
    ADD COLUMN metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
    ADD CONSTRAINT audit_events_operation_check
        CHECK (operation IN ('insert', 'update', 'delete', 'export')),
    ADD CONSTRAINT audit_events_actor_provenance_check CHECK (
        (actor_type = 'employee' AND actor_employee_id IS NOT NULL)
        OR (actor_type = 'legacy')
        OR (actor_type = 'system' AND actor_employee_id IS NULL AND source_event_id IS NULL)
        OR (actor_type = 'integration' AND actor_employee_id IS NULL AND actor_source IS NOT NULL AND source_event_id IS NOT NULL)
    );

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
    v_actor_employee_id uuid;
    v_actor_type text;
    v_actor_source text;
    v_source_event_id uuid;
    v_metadata jsonb := '{}'::jsonb;
BEGIN
    IF TG_OP <> 'INSERT' THEN v_old := to_jsonb(OLD); END IF;
    IF TG_OP <> 'DELETE' THEN v_new := to_jsonb(NEW); END IF;
    v_entity_id := COALESCE(v_new ->> 'id', v_new ->> 'product_id', v_old ->> 'id', v_old ->> 'product_id');

    IF TG_OP = 'INSERT' THEN
        SELECT COALESCE(array_agg(k ORDER BY k), ARRAY[]::text[])
        INTO v_changed_fields FROM jsonb_object_keys(v_new) AS keys(k);
    ELSIF TG_OP = 'DELETE' THEN
        SELECT COALESCE(array_agg(k ORDER BY k), ARRAY[]::text[])
        INTO v_changed_fields FROM jsonb_object_keys(v_old) AS keys(k);
    ELSE
        SELECT COALESCE(array_agg(n.key ORDER BY n.key), ARRAY[]::text[])
        INTO v_changed_fields
        FROM jsonb_each(v_new) AS n
        FULL JOIN jsonb_each(v_old) AS o USING (key)
        WHERE n.value IS DISTINCT FROM o.value;
    END IF;

    v_actor_employee_id := public.current_employee_id();
    v_actor_type := NULLIF(current_setting('nexus.actor_type', true), '');
    v_actor_source := NULLIF(current_setting('nexus.actor_source', true), '');
    v_source_event_id := NULLIF(current_setting('nexus.source_event_id', true), '')::uuid;

    IF v_actor_type IS NULL OR v_actor_type NOT IN ('system', 'integration') THEN
        v_actor_type := CASE WHEN v_actor_employee_id IS NULL THEN 'legacy' ELSE 'employee' END;
    END IF;
    IF v_actor_type IN ('system', 'integration') THEN
        v_actor_employee_id := NULL;
    END IF;
    IF v_actor_type = 'integration' AND (v_actor_source IS NULL OR v_source_event_id IS NULL) THEN
        RAISE EXCEPTION 'Integration audit events require a source and source event id' USING ERRCODE = '23514';
    END IF;
    IF TG_TABLE_NAME = 'orders' AND TG_OP = 'UPDATE'
       AND (v_old -> 'sales_employee_id') IS DISTINCT FROM (v_new -> 'sales_employee_id') THEN
        v_metadata := jsonb_build_object(
            'sales_employee_id_old', v_old -> 'sales_employee_id',
            'sales_employee_id_new', v_new -> 'sales_employee_id'
        );
    END IF;

    INSERT INTO public.audit_events (
        entity_type, entity_id, operation, changed_fields, actor_employee_id,
        actor_type, actor_source, source_event_id, metadata
    )
    VALUES (
        TG_TABLE_NAME, COALESCE(v_entity_id, 'unknown'), lower(TG_OP), v_changed_fields,
        v_actor_employee_id, v_actor_type, v_actor_source, v_source_event_id, v_metadata
    );

    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    RETURN NEW;
END;
$$;

CREATE TABLE public.commission_plans (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name text NOT NULL CHECK (btrim(name) <> ''),
    currency_code text NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    is_active boolean NOT NULL DEFAULT true,
    created_by_employee_id uuid NOT NULL REFERENCES public.employees(id) ON DELETE RESTRICT,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (name, currency_code)
);

CREATE TABLE public.commission_plan_tiers (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    plan_id uuid NOT NULL REFERENCES public.commission_plans(id) ON DELETE RESTRICT,
    tier_number integer NOT NULL CHECK (tier_number > 0),
    lower_sales numeric(12,2) NOT NULL CHECK (lower_sales >= 0),
    upper_sales numeric(12,2) NULL CHECK (upper_sales IS NULL OR upper_sales > lower_sales),
    rate_percent numeric(7,4) NOT NULL CHECK (rate_percent >= 0 AND rate_percent <= 100),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (plan_id, tier_number)
);
CREATE INDEX commission_plan_tiers_plan_range_idx ON public.commission_plan_tiers (plan_id, lower_sales, upper_sales);

CREATE TABLE public.employee_commission_plans (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    employee_id uuid NOT NULL REFERENCES public.employees(id) ON DELETE RESTRICT,
    plan_id uuid NOT NULL REFERENCES public.commission_plans(id) ON DELETE RESTRICT,
    starts_on date NOT NULL,
    ends_on date NULL,
    created_by_employee_id uuid NOT NULL REFERENCES public.employees(id) ON DELETE RESTRICT,
    created_at timestamptz NOT NULL DEFAULT now(),
    CHECK (ends_on IS NULL OR ends_on > starts_on)
);
CREATE INDEX employee_commission_plans_employee_range_idx
    ON public.employee_commission_plans (employee_id, starts_on, ends_on);
CREATE INDEX employee_commission_plans_plan_idx ON public.employee_commission_plans (plan_id);

CREATE TABLE public.commission_periods (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    period_start date NOT NULL,
    period_end date NOT NULL,
    timezone text NOT NULL DEFAULT 'Africa/Cairo',
    currency_code text NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    status text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'calculated', 'approved')),
    calculated_at timestamptz NULL,
    calculated_by_employee_id uuid NULL REFERENCES public.employees(id) ON DELETE RESTRICT,
    approved_at timestamptz NULL,
    approved_by_employee_id uuid NULL REFERENCES public.employees(id) ON DELETE RESTRICT,
    created_by_employee_id uuid NOT NULL REFERENCES public.employees(id) ON DELETE RESTRICT,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (period_start),
    CHECK (date_trunc('month', period_start)::date = period_start),
    CHECK (period_end = (period_start + interval '1 month')::date),
    CHECK ((status = 'open' AND calculated_at IS NULL AND approved_at IS NULL AND approved_by_employee_id IS NULL)
        OR (status = 'calculated' AND calculated_at IS NOT NULL AND approved_at IS NULL AND approved_by_employee_id IS NULL)
        OR (status = 'approved' AND calculated_at IS NOT NULL AND approved_at IS NOT NULL AND approved_by_employee_id IS NOT NULL))
);

CREATE TABLE public.sales_targets (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    period_id uuid NOT NULL REFERENCES public.commission_periods(id) ON DELETE RESTRICT,
    employee_id uuid NOT NULL REFERENCES public.employees(id) ON DELETE RESTRICT,
    metric text NOT NULL DEFAULT 'monthly_net_sales' CHECK (metric = 'monthly_net_sales'),
    target_amount numeric(12,2) NOT NULL CHECK (target_amount >= 0),
    created_by_employee_id uuid NOT NULL REFERENCES public.employees(id) ON DELETE RESTRICT,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (period_id, employee_id, metric)
);
CREATE INDEX sales_targets_employee_period_idx ON public.sales_targets (employee_id, period_id);

CREATE TABLE public.commission_entries (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    period_id uuid NOT NULL REFERENCES public.commission_periods(id) ON DELETE RESTRICT,
    order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE RESTRICT,
    employee_id uuid NOT NULL REFERENCES public.employees(id) ON DELETE RESTRICT,
    plan_id uuid NOT NULL REFERENCES public.commission_plans(id) ON DELETE RESTRICT,
    entry_type text NOT NULL CHECK (entry_type IN ('sale', 'reversal')),
    currency_code text NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    sales_base numeric(12,2) NOT NULL CHECK (sales_base >= 0),
    commission_amount numeric(12,2) NOT NULL,
    rate_snapshot_percent numeric(7,4) NOT NULL CHECK (rate_snapshot_percent >= 0 AND rate_snapshot_percent <= 100),
    tier_snapshot jsonb NOT NULL DEFAULT '[]'::jsonb,
    reversal_of_entry_id uuid NULL REFERENCES public.commission_entries(id) ON DELETE RESTRICT,
    reversal_reason_code text NULL,
    reversal_explanation text NULL,
    created_by_employee_id uuid NOT NULL REFERENCES public.employees(id) ON DELETE RESTRICT,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (order_id, employee_id, entry_type),
    UNIQUE (reversal_of_entry_id),
    CHECK (
        (entry_type = 'sale' AND commission_amount >= 0 AND reversal_of_entry_id IS NULL
            AND reversal_reason_code IS NULL AND reversal_explanation IS NULL)
        OR (entry_type = 'reversal' AND commission_amount < 0 AND reversal_of_entry_id IS NOT NULL
            AND reversal_reason_code IS NOT NULL
            AND reversal_reason_code IN ('calculation_error', 'plan_error', 'attribution_error', 'duplicate_entry')
            AND btrim(COALESCE(reversal_explanation, '')) <> '')
    )
);
CREATE INDEX commission_entries_employee_period_idx ON public.commission_entries (employee_id, period_id);
CREATE INDEX commission_entries_period_idx ON public.commission_entries (period_id, created_at);

CREATE OR REPLACE FUNCTION public.guard_commission_tier_overlap()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog, public
AS $$
BEGIN
    PERFORM id FROM public.commission_plans WHERE id = NEW.plan_id FOR UPDATE;
    IF EXISTS (
        SELECT 1 FROM public.employee_commission_plans AS ecp WHERE ecp.plan_id = NEW.plan_id
    ) THEN
        RAISE EXCEPTION 'Assigned commission plans are immutable; create a new plan version' USING ERRCODE = '23514';
    END IF;
    IF EXISTS (
        SELECT 1 FROM public.commission_plan_tiers AS t
        WHERE t.plan_id = NEW.plan_id
          AND t.tier_number <> NEW.tier_number
          AND NEW.lower_sales < COALESCE(t.upper_sales, 9999999999.99::numeric)
          AND t.lower_sales < COALESCE(NEW.upper_sales, 9999999999.99::numeric)
    ) THEN
        RAISE EXCEPTION 'Commission tier ranges cannot overlap' USING ERRCODE = '23P01';
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER commission_plan_tiers_no_overlap
BEFORE INSERT OR UPDATE ON public.commission_plan_tiers
FOR EACH ROW EXECUTE FUNCTION public.guard_commission_tier_overlap();

CREATE OR REPLACE FUNCTION public.guard_employee_commission_plan_overlap()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog, public
AS $$
BEGIN
    PERFORM id FROM public.employees WHERE id = NEW.employee_id FOR UPDATE;
    IF EXISTS (
        SELECT 1 FROM public.commission_periods AS p
        WHERE p.status IN ('calculated', 'approved')
          AND daterange(p.period_start, p.period_end, '[)')
              && daterange(NEW.starts_on, NEW.ends_on, '[)')
    ) THEN
        RAISE EXCEPTION 'Plan assignments cannot be added or changed for a calculated period' USING ERRCODE = '23514';
    END IF;
    IF EXISTS (
        SELECT 1 FROM public.employee_commission_plans AS ecp
        WHERE ecp.employee_id = NEW.employee_id
          AND ecp.id <> COALESCE(NEW.id, '00000000-0000-0000-0000-000000000000'::uuid)
          AND daterange(ecp.starts_on, ecp.ends_on, '[)') && daterange(NEW.starts_on, NEW.ends_on, '[)')
    ) THEN
        RAISE EXCEPTION 'An employee cannot have overlapping commission plan assignments' USING ERRCODE = '23P01';
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER employee_commission_plans_no_overlap
BEFORE INSERT OR UPDATE ON public.employee_commission_plans
FOR EACH ROW EXECUTE FUNCTION public.guard_employee_commission_plan_overlap();

CREATE OR REPLACE FUNCTION public.guard_commission_period()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog, public
AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name = NEW.timezone) THEN
        RAISE EXCEPTION 'Unknown commission timezone: %', NEW.timezone USING ERRCODE = '22023';
    END IF;
    IF NEW.currency_code <> (SELECT currency_code FROM public.store_settings WHERE id = true) THEN
        RAISE EXCEPTION 'The period currency must match the configured store currency' USING ERRCODE = '23514';
    END IF;
    IF TG_OP = 'UPDATE' THEN
        IF OLD.status = 'approved' THEN
            RAISE EXCEPTION 'Approved commission periods are immutable' USING ERRCODE = '23514';
        END IF;
        IF OLD.status = 'open' AND NEW.status NOT IN ('open', 'calculated') THEN
            RAISE EXCEPTION 'An open period must be calculated before approval' USING ERRCODE = '23514';
        END IF;
        IF OLD.status = 'calculated' AND NEW.status NOT IN ('calculated', 'approved') THEN
            RAISE EXCEPTION 'A calculated period cannot return to open' USING ERRCODE = '23514';
        END IF;
        IF OLD.status <> 'open' AND ROW(NEW.period_start, NEW.period_end, NEW.timezone)
           IS DISTINCT FROM ROW(OLD.period_start, OLD.period_end, OLD.timezone) THEN
            RAISE EXCEPTION 'A calculated period definition is immutable' USING ERRCODE = '23514';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER commission_periods_guard
BEFORE INSERT OR UPDATE ON public.commission_periods
FOR EACH ROW EXECUTE FUNCTION public.guard_commission_period();

CREATE OR REPLACE FUNCTION public.guard_commission_entry()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_period_status text;
    v_period_currency text;
    v_original public.commission_entries%ROWTYPE;
    v_original_period_status text;
BEGIN
    IF TG_OP <> 'INSERT' THEN
        RAISE EXCEPTION 'Commission entries are immutable; use a reversal entry' USING ERRCODE = '23514';
    END IF;
    SELECT status, currency_code INTO v_period_status, v_period_currency
    FROM public.commission_periods WHERE id = NEW.period_id FOR UPDATE;
    IF v_period_status IS DISTINCT FROM 'open' THEN
        RAISE EXCEPTION 'Commission entries can only be inserted into an open period' USING ERRCODE = '23514';
    END IF;
    IF NEW.currency_code <> v_period_currency THEN
        RAISE EXCEPTION 'Commission entry currency must match its period' USING ERRCODE = '23514';
    END IF;
    IF NEW.entry_type = 'sale' AND NOT EXISTS (
        SELECT 1 FROM public.orders AS o
        JOIN public.commission_plans AS p ON p.id = NEW.plan_id
        WHERE o.id = NEW.order_id AND o.currency_code = NEW.currency_code
          AND p.currency_code = NEW.currency_code
    ) THEN
        RAISE EXCEPTION 'Commission entry currency must match its order and plan' USING ERRCODE = '23514';
    END IF;
    IF NEW.entry_type = 'reversal' THEN
        SELECT e.* INTO v_original
        FROM public.commission_entries AS e
        WHERE e.id = NEW.reversal_of_entry_id
        FOR UPDATE OF e, p;
        SELECT p.status INTO v_original_period_status FROM public.commission_periods AS p WHERE p.id = v_original.period_id;
        IF NOT FOUND OR v_original.entry_type <> 'sale' OR v_original_period_status <> 'approved'
           OR NEW.order_id <> v_original.order_id OR NEW.employee_id <> v_original.employee_id
           OR NEW.plan_id <> v_original.plan_id OR NEW.currency_code <> v_original.currency_code
           OR NEW.commission_amount <> -v_original.commission_amount THEN
            RAISE EXCEPTION 'A reversal must exactly reverse one approved sale entry' USING ERRCODE = '23514';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER commission_entries_guard
BEFORE INSERT OR UPDATE OR DELETE ON public.commission_entries
FOR EACH ROW EXECUTE FUNCTION public.guard_commission_entry();

CREATE OR REPLACE FUNCTION public.current_employee_role()
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
    SELECT e.role FROM public.employees AS e WHERE e.id = public.current_employee_id()
$$;

CREATE OR REPLACE FUNCTION public.is_current_owner()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
    SELECT public.current_employee_role() = 'owner'
$$;

CREATE OR REPLACE FUNCTION public.employee_in_current_scope(p_employee_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
    SELECT CASE
        WHEN public.is_current_owner() THEN true
        WHEN p_employee_id = public.current_employee_id() THEN true
        WHEN public.current_employee_role() = 'sales_manager' THEN EXISTS (
            SELECT 1 FROM public.employees AS e
            WHERE e.id = p_employee_id AND e.manager_employee_id = public.current_employee_id() AND e.is_active
        )
        ELSE false
    END
$$;

CREATE OR REPLACE FUNCTION public.employee_can_access_request(p_request_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
    SELECT public.is_current_owner() OR EXISTS (
        SELECT 1 FROM public.customer_requests AS r
        WHERE r.id = p_request_id AND public.employee_in_current_scope(r.assigned_employee_id)
    )
$$;

CREATE OR REPLACE FUNCTION public.employee_can_access_customer(p_customer_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
    SELECT public.is_current_owner() OR EXISTS (
        SELECT 1 FROM public.customers AS c
        WHERE c.id = p_customer_id AND (
            public.employee_in_current_scope(c.created_by_employee_id)
            OR EXISTS (
                SELECT 1 FROM public.customer_requests AS r
                WHERE r.customer_id = c.id AND public.employee_can_access_request(r.id)
            )
        )
    )
$$;

CREATE OR REPLACE FUNCTION public.employee_can_access_conversation(p_conversation_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
    SELECT public.is_current_owner() OR EXISTS (
        SELECT 1 FROM public.customer_requests AS r
        WHERE r.conversation_id = p_conversation_id AND public.employee_can_access_request(r.id)
    )
$$;

CREATE OR REPLACE FUNCTION public.employee_can_access_order(p_order_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
    SELECT public.is_current_owner() OR EXISTS (
        SELECT 1
        FROM public.orders AS o
        LEFT JOIN public.customer_requests AS r ON r.id = o.request_id
        WHERE o.id = p_order_id AND (
            (public.current_employee_role() = 'sales_manager'
                AND (public.employee_in_current_scope(o.sales_employee_id)
                    OR (r.id IS NOT NULL AND public.employee_can_access_request(r.id))))
            OR (public.current_employee_role() = 'sales_agent'
                AND (o.sales_employee_id = public.current_employee_id()
                    OR r.assigned_employee_id = public.current_employee_id()))
            OR (public.current_employee_role() = 'support_agent'
                AND r.assigned_employee_id = public.current_employee_id())
        )
    )
$$;

CREATE OR REPLACE FUNCTION public.employee_can_access_task(p_task_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
    SELECT public.is_current_owner() OR EXISTS (
        SELECT 1 FROM public.tasks AS t
        WHERE t.id = p_task_id AND public.employee_in_current_scope(t.assigned_employee_id)
    )
$$;

CREATE OR REPLACE FUNCTION public.employee_can_access_activity(p_activity_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
    SELECT public.is_current_owner() OR EXISTS (
        SELECT 1 FROM public.activities AS a
        WHERE a.id = p_activity_id AND (
            (a.request_id IS NOT NULL AND public.employee_can_access_request(a.request_id))
            OR (a.order_id IS NOT NULL AND public.employee_can_access_order(a.order_id))
            OR (a.customer_id IS NOT NULL AND public.employee_can_access_customer(a.customer_id))
        )
    )
$$;

CREATE OR REPLACE FUNCTION public.can_read_commission_employee(p_employee_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
    SELECT public.is_current_owner()
        OR (public.current_employee_role() IN ('sales_manager', 'sales_agent')
            AND public.employee_in_current_scope(p_employee_id))
$$;

CREATE OR REPLACE FUNCTION public.can_read_commission_period(p_period_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
    SELECT public.is_current_owner() OR (
        public.current_employee_role() IN ('sales_manager', 'sales_agent')
        AND EXISTS (
            SELECT 1 FROM public.commission_periods AS p
            WHERE p.id = p_period_id AND (
                EXISTS (SELECT 1 FROM public.sales_targets AS st
                    WHERE st.period_id = p.id AND public.can_read_commission_employee(st.employee_id))
                OR EXISTS (SELECT 1 FROM public.commission_entries AS ce
                    WHERE ce.period_id = p.id AND public.can_read_commission_employee(ce.employee_id))
                OR EXISTS (SELECT 1 FROM public.employee_commission_plans AS ecp
                    WHERE public.can_read_commission_employee(ecp.employee_id)
                      AND ecp.starts_on < p.period_end
                      AND COALESCE(ecp.ends_on, DATE '9999-12-31') > p.period_start)
            )
        )
    )
$$;

ALTER TABLE public.commission_plans ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.commission_plan_tiers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.employee_commission_plans ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sales_targets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.commission_periods ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.commission_entries ENABLE ROW LEVEL SECURITY;

DO $$
DECLARE
    v_table text;
BEGIN
    FOREACH v_table IN ARRAY ARRAY[
        'store_settings', 'employees', 'customers', 'customer_contacts', 'customer_addresses',
        'conversations', 'customer_requests', 'products', 'orders', 'order_items', 'stock_movements',
        'stock_reservations', 'delivery_agents', 'delivery_attempts', 'tasks', 'activities',
        'order_events', 'audit_events', 'integration_events', 'commission_plans',
        'commission_plan_tiers', 'employee_commission_plans', 'sales_targets',
        'commission_periods', 'commission_entries'
    ] LOOP
        EXECUTE format(
            'CREATE POLICY owner_manage ON public.%I FOR ALL TO authenticated USING (public.is_current_owner()) WITH CHECK (public.is_current_owner())',
            v_table
        );
    END LOOP;
END;
$$;

CREATE POLICY employee_read_scope ON public.employees
FOR SELECT TO authenticated USING (public.employee_in_current_scope(id));
CREATE POLICY store_settings_employee_read ON public.store_settings
FOR SELECT TO authenticated USING (public.current_employee_id() IS NOT NULL);
CREATE POLICY customers_employee_read ON public.customers
FOR SELECT TO authenticated USING (public.employee_can_access_customer(id));
CREATE POLICY customer_contacts_employee_read ON public.customer_contacts
FOR SELECT TO authenticated USING (public.employee_can_access_customer(customer_id));
CREATE POLICY customer_addresses_employee_read ON public.customer_addresses
FOR SELECT TO authenticated USING (public.employee_can_access_customer(customer_id));
CREATE POLICY conversations_employee_read ON public.conversations
FOR SELECT TO authenticated USING (public.employee_can_access_conversation(id));
CREATE POLICY customer_requests_employee_read ON public.customer_requests
FOR SELECT TO authenticated USING (public.employee_can_access_request(id));
CREATE POLICY products_employee_read ON public.products
FOR SELECT TO authenticated USING (public.current_employee_id() IS NOT NULL);
CREATE POLICY delivery_agents_employee_read ON public.delivery_agents
FOR SELECT TO authenticated USING (public.current_employee_id() IS NOT NULL);
CREATE POLICY orders_employee_read ON public.orders
FOR SELECT TO authenticated USING (public.employee_can_access_order(id));
CREATE POLICY order_items_employee_read ON public.order_items
FOR SELECT TO authenticated USING (public.employee_can_access_order(order_id));
CREATE POLICY stock_movements_employee_read ON public.stock_movements
FOR SELECT TO authenticated USING (
    (public.current_employee_role() IN ('owner', 'sales_manager', 'sales_agent') AND
        (order_id IS NULL OR public.employee_can_access_order(order_id)))
    OR (public.current_employee_role() = 'support_agent' AND order_id IS NOT NULL AND public.employee_can_access_order(order_id))
);
CREATE POLICY stock_reservations_employee_read ON public.stock_reservations
FOR SELECT TO authenticated USING (
    EXISTS (SELECT 1 FROM public.order_items AS oi
        WHERE oi.id = order_item_id AND public.employee_can_access_order(oi.order_id))
);
CREATE POLICY delivery_attempts_employee_read ON public.delivery_attempts
FOR SELECT TO authenticated USING (public.employee_can_access_order(order_id));
CREATE POLICY tasks_employee_read ON public.tasks
FOR SELECT TO authenticated USING (public.employee_can_access_task(id));
CREATE POLICY activities_employee_read ON public.activities
FOR SELECT TO authenticated USING (public.employee_can_access_activity(id));
CREATE POLICY order_events_employee_read ON public.order_events
FOR SELECT TO authenticated USING (public.employee_can_access_order(order_id));

CREATE POLICY commission_plans_read_scope ON public.commission_plans
FOR SELECT TO authenticated USING (
    public.is_current_owner() OR EXISTS (
        SELECT 1 FROM public.employee_commission_plans AS ecp
        WHERE ecp.plan_id = id AND public.can_read_commission_employee(ecp.employee_id)
    )
);
CREATE POLICY commission_tiers_read_scope ON public.commission_plan_tiers
FOR SELECT TO authenticated USING (
    public.is_current_owner() OR EXISTS (
        SELECT 1 FROM public.employee_commission_plans AS ecp
        WHERE ecp.plan_id = public.commission_plan_tiers.plan_id
          AND public.can_read_commission_employee(ecp.employee_id)
    )
);
CREATE POLICY employee_commission_plans_read_scope ON public.employee_commission_plans
FOR SELECT TO authenticated USING (public.can_read_commission_employee(employee_id));
CREATE POLICY sales_targets_read_scope ON public.sales_targets
FOR SELECT TO authenticated USING (public.can_read_commission_employee(employee_id));
CREATE POLICY commission_periods_read_scope ON public.commission_periods
FOR SELECT TO authenticated USING (public.can_read_commission_period(id));
CREATE POLICY commission_entries_read_scope ON public.commission_entries
FOR SELECT TO authenticated USING (public.can_read_commission_employee(employee_id));

-- Grants and RLS work together: non-Owner write policies do not exist.
REVOKE ALL ON ALL TABLES IN SCHEMA public FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA public TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE
    public.store_settings, public.employees, public.customers, public.customer_contacts,
    public.customer_addresses, public.conversations, public.customer_requests, public.products,
    public.stock_movements, public.stock_reservations, public.delivery_agents, public.tasks,
    public.activities
TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE
    public.orders, public.order_items, public.delivery_attempts
TO authenticated;
GRANT SELECT ON TABLE
    public.order_events, public.audit_events, public.integration_events,
    public.commission_plans, public.commission_plan_tiers, public.employee_commission_plans,
    public.sales_targets, public.commission_periods, public.commission_entries
TO authenticated;
REVOKE INSERT, UPDATE, DELETE ON TABLE
    public.order_events, public.audit_events, public.integration_events,
    public.commission_plans, public.commission_plan_tiers, public.employee_commission_plans,
    public.sales_targets, public.commission_periods, public.commission_entries
FROM authenticated;
REVOKE SELECT ON TABLE public.orders, public.order_items, public.delivery_attempts FROM authenticated;
GRANT SELECT (
    id, order_number, customer_id, request_id, status, currency_code, delivery_fee,
    delivery_recipient, delivery_phone, delivery_address_line, delivery_area, delivery_city,
    delivery_postal_code, delivery_instructions, confirmed_at, sales_employee_id, created_at, updated_at
) ON public.orders TO authenticated;
GRANT SELECT (id, order_id, product_id, product_name_snapshot, unit_code_snapshot, quantity, line_total)
    ON public.order_items TO authenticated;
GRANT SELECT (
    id, order_id, attempt_number, delivery_agent_id, status, assigned_at, dispatched_at,
    delivered_at, failed_at, failure_reason
) ON public.delivery_attempts TO authenticated;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO authenticated;

CREATE VIEW public.v_support_delivery
WITH (security_invoker = true)
AS
SELECT o.id AS order_id, o.order_number, o.status AS order_status,
       o.delivery_recipient, o.delivery_phone, o.delivery_address_line,
       o.delivery_area, o.delivery_city, da.id AS delivery_attempt_id,
       da.attempt_number, da.status AS delivery_status, da.dispatched_at,
       da.delivered_at, da.failed_at, da.failure_reason
FROM public.orders AS o
LEFT JOIN public.delivery_attempts AS da ON da.order_id = o.id;

CREATE VIEW public.v_target_achievement
WITH (security_invoker = true)
AS
WITH delivered_sales AS (
    SELECT o.sales_employee_id AS employee_id, p.id AS period_id,
           SUM(oi.line_total)::numeric(12,2) AS net_sales
    FROM public.commission_periods AS p
    JOIN public.delivery_attempts AS da
      ON da.status = 'delivered'
     AND (da.delivered_at AT TIME ZONE p.timezone)::date >= p.period_start
     AND (da.delivered_at AT TIME ZONE p.timezone)::date < p.period_end
    JOIN public.orders AS o ON o.id = da.order_id AND o.status = 'delivered'
    JOIN public.order_items AS oi ON oi.order_id = o.id
    GROUP BY o.sales_employee_id, p.id
)
SELECT st.employee_id, st.period_id, p.period_start, p.period_end, p.status AS period_status,
       p.currency_code, st.target_amount, COALESCE(ds.net_sales, 0)::numeric(12,2) AS achieved_sales,
       GREATEST(st.target_amount - COALESCE(ds.net_sales, 0), 0)::numeric(12,2) AS remaining_sales,
       CASE WHEN st.target_amount = 0 THEN NULL
            ELSE round((COALESCE(ds.net_sales, 0) / st.target_amount) * 100, 2)
       END AS achievement_percent
FROM public.sales_targets AS st
JOIN public.commission_periods AS p ON p.id = st.period_id
LEFT JOIN delivered_sales AS ds ON ds.employee_id = st.employee_id AND ds.period_id = p.id;

CREATE VIEW public.v_commission_statement
WITH (security_invoker = true)
AS
SELECT ce.id AS commission_entry_id, ce.employee_id, ce.period_id,
       cp.period_start, cp.period_end, cp.status AS period_status,
       ce.currency_code, ce.order_id, ce.entry_type, ce.sales_base, ce.commission_amount,
       ce.rate_snapshot_percent, ce.tier_snapshot, ce.reversal_of_entry_id,
       ce.reversal_reason_code, ce.reversal_explanation, ce.created_at
FROM public.commission_entries AS ce
JOIN public.commission_periods AS cp ON cp.id = ce.period_id;

CREATE VIEW public.v_team_performance
WITH (security_invoker = true)
AS
SELECT a.employee_id, e.display_name, a.period_id, a.period_start, a.period_end,
       a.period_status, a.currency_code, a.target_amount, a.achieved_sales, a.remaining_sales,
       a.achievement_percent, COALESCE(SUM(ce.commission_amount), 0)::numeric(12,2) AS commission_total
FROM public.v_target_achievement AS a
JOIN public.employees AS e ON e.id = a.employee_id
LEFT JOIN public.commission_entries AS ce
  ON ce.employee_id = a.employee_id AND ce.period_id = a.period_id
GROUP BY a.employee_id, e.display_name, a.period_id, a.period_start, a.period_end,
         a.period_status, a.currency_code, a.target_amount, a.achieved_sales, a.remaining_sales, a.achievement_percent;

REVOKE ALL ON public.v_support_delivery, public.v_target_achievement,
    public.v_commission_statement, public.v_team_performance FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.v_support_delivery, public.v_target_achievement,
    public.v_commission_statement, public.v_team_performance TO authenticated;

CREATE OR REPLACE FUNCTION public.create_commission_plan(p_name text, p_currency_code text)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_owner_id uuid := public.require_active_owner_employee_id();
    v_id uuid;
BEGIN
    IF btrim(COALESCE(p_name, '')) = '' OR p_currency_code !~ '^[A-Z]{3}$' THEN
        RAISE EXCEPTION 'Plan name and ISO currency code are required' USING ERRCODE = '22023';
    END IF;
    IF p_currency_code <> (SELECT currency_code FROM public.store_settings WHERE id = true) THEN
        RAISE EXCEPTION 'The plan currency must match the configured store currency' USING ERRCODE = '23514';
    END IF;
    INSERT INTO public.commission_plans (name, currency_code, created_by_employee_id)
    VALUES (btrim(p_name), p_currency_code, v_owner_id)
    RETURNING id INTO v_id;
    RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.set_commission_plan_tier(
    p_plan_id uuid, p_tier_number integer, p_lower_sales numeric,
    p_upper_sales numeric, p_rate_percent numeric
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
BEGIN
    PERFORM public.require_active_owner_employee_id();
    IF p_tier_number <= 0 OR p_lower_sales < 0 OR
       (p_upper_sales IS NOT NULL AND p_upper_sales <= p_lower_sales) OR
       p_rate_percent < 0 OR p_rate_percent > 100 THEN
        RAISE EXCEPTION 'Invalid progressive commission tier' USING ERRCODE = '22023';
    END IF;
    PERFORM id FROM public.commission_plans WHERE id = p_plan_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Commission plan not found' USING ERRCODE = 'P0002'; END IF;
    INSERT INTO public.commission_plan_tiers (plan_id, tier_number, lower_sales, upper_sales, rate_percent)
    VALUES (p_plan_id, p_tier_number, p_lower_sales, p_upper_sales, p_rate_percent)
    ON CONFLICT (plan_id, tier_number) DO UPDATE
       SET lower_sales = EXCLUDED.lower_sales,
           upper_sales = EXCLUDED.upper_sales,
           rate_percent = EXCLUDED.rate_percent;
END;
$$;

CREATE OR REPLACE FUNCTION public.set_commission_plan_active(p_plan_id uuid, p_is_active boolean)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
BEGIN
    PERFORM public.require_active_owner_employee_id();
    UPDATE public.commission_plans SET is_active = p_is_active WHERE id = p_plan_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'Commission plan not found' USING ERRCODE = 'P0002'; END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.assign_employee_commission_plan(
    p_employee_id uuid, p_plan_id uuid, p_starts_on date, p_ends_on date DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_owner_id uuid := public.require_active_owner_employee_id();
    v_id uuid;
BEGIN
    IF p_ends_on IS NOT NULL AND p_ends_on <= p_starts_on THEN
        RAISE EXCEPTION 'The assignment end must be after its start' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.employees WHERE id = p_employee_id AND is_active) THEN
        RAISE EXCEPTION 'An active employee is required' USING ERRCODE = '23514';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.commission_plans WHERE id = p_plan_id AND is_active) THEN
        RAISE EXCEPTION 'An active commission plan is required' USING ERRCODE = '23514';
    END IF;
    INSERT INTO public.employee_commission_plans (employee_id, plan_id, starts_on, ends_on, created_by_employee_id)
    VALUES (p_employee_id, p_plan_id, p_starts_on, p_ends_on, v_owner_id)
    RETURNING id INTO v_id;
    RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.create_commission_period(p_period_start date)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_owner_id uuid := public.require_active_owner_employee_id();
    v_timezone text;
    v_currency_code text;
    v_id uuid;
BEGIN
    IF date_trunc('month', p_period_start)::date <> p_period_start THEN
        RAISE EXCEPTION 'A commission period must start on the first day of a month' USING ERRCODE = '22023';
    END IF;
    SELECT timezone, currency_code INTO v_timezone, v_currency_code
    FROM public.store_settings WHERE id = true;
    INSERT INTO public.commission_periods (
        period_start, period_end, timezone, currency_code, created_by_employee_id
    ) VALUES (
        p_period_start, (p_period_start + interval '1 month')::date,
        v_timezone, v_currency_code, v_owner_id
    ) RETURNING id INTO v_id;
    RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.set_sales_target(p_period_id uuid, p_employee_id uuid, p_target_amount numeric)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_owner_id uuid := public.require_active_owner_employee_id();
    v_id uuid;
BEGIN
    IF p_target_amount < 0 THEN RAISE EXCEPTION 'Target cannot be negative' USING ERRCODE = '22023'; END IF;
    PERFORM id FROM public.commission_periods WHERE id = p_period_id AND status = 'open' FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'An open commission period is required' USING ERRCODE = '23514'; END IF;
    IF NOT EXISTS (SELECT 1 FROM public.employees WHERE id = p_employee_id AND is_active) THEN
        RAISE EXCEPTION 'An active employee is required' USING ERRCODE = '23514';
    END IF;
    INSERT INTO public.sales_targets (period_id, employee_id, target_amount, created_by_employee_id)
    VALUES (p_period_id, p_employee_id, p_target_amount, v_owner_id)
    ON CONFLICT (period_id, employee_id, metric) DO UPDATE
       SET target_amount = EXCLUDED.target_amount, updated_at = now()
    RETURNING id INTO v_id;
    RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.calculate_commission_period(p_period_id uuid)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_owner_id uuid := public.require_active_owner_employee_id();
    v_period public.commission_periods%ROWTYPE;
    v_count integer;
BEGIN
    SELECT * INTO v_period FROM public.commission_periods WHERE id = p_period_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Commission period not found' USING ERRCODE = 'P0002'; END IF;
    IF v_period.status = 'approved' THEN RAISE EXCEPTION 'Approved periods cannot be recalculated' USING ERRCODE = '23514'; END IF;
    IF v_period.status = 'calculated' THEN
        SELECT count(*)::integer INTO v_count FROM public.commission_entries
        WHERE period_id = p_period_id AND entry_type = 'sale';
        RETURN v_count;
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.orders AS o
        JOIN public.delivery_attempts AS da ON da.order_id = o.id AND da.status = 'delivered'
        WHERE o.status = 'delivered'
          AND (da.delivered_at AT TIME ZONE v_period.timezone)::date >= v_period.period_start
          AND (da.delivered_at AT TIME ZONE v_period.timezone)::date < v_period.period_end
          AND o.sales_employee_id IS NULL
    ) THEN
        RAISE EXCEPTION 'Every delivered order needs a salesperson before period calculation' USING ERRCODE = '23514';
    END IF;
    IF EXISTS (
        SELECT 1 FROM public.orders AS o
        JOIN public.delivery_attempts AS da ON da.order_id = o.id AND da.status = 'delivered'
        WHERE o.status = 'delivered'
          AND (da.delivered_at AT TIME ZONE v_period.timezone)::date >= v_period.period_start
          AND (da.delivered_at AT TIME ZONE v_period.timezone)::date < v_period.period_end
          AND NOT EXISTS (
              SELECT 1 FROM public.employee_commission_plans AS ecp
              WHERE ecp.employee_id = o.sales_employee_id
                AND ecp.starts_on <= (da.delivered_at AT TIME ZONE v_period.timezone)::date
                AND (ecp.ends_on IS NULL OR ecp.ends_on > (da.delivered_at AT TIME ZONE v_period.timezone)::date)
          )
    ) THEN
        RAISE EXCEPTION 'Every credited employee needs an effective commission plan' USING ERRCODE = '23514';
    END IF;
    IF EXISTS (
        SELECT 1
        FROM public.orders AS o
        JOIN public.delivery_attempts AS da ON da.order_id = o.id AND da.status = 'delivered'
        JOIN public.employee_commission_plans AS ecp
          ON ecp.employee_id = o.sales_employee_id
         AND ecp.starts_on <= (da.delivered_at AT TIME ZONE v_period.timezone)::date
         AND (ecp.ends_on IS NULL OR ecp.ends_on > (da.delivered_at AT TIME ZONE v_period.timezone)::date)
        JOIN public.commission_plans AS cp ON cp.id = ecp.plan_id
        WHERE o.status = 'delivered'
          AND (da.delivered_at AT TIME ZONE v_period.timezone)::date >= v_period.period_start
          AND (da.delivered_at AT TIME ZONE v_period.timezone)::date < v_period.period_end
          AND (o.currency_code <> v_period.currency_code OR cp.currency_code <> v_period.currency_code)
    ) THEN
        RAISE EXCEPTION 'Delivered order, plan, and period currencies must match' USING ERRCODE = '23514';
    END IF;

    PERFORM o.id
    FROM public.orders AS o
    JOIN public.delivery_attempts AS da ON da.order_id = o.id AND da.status = 'delivered'
    WHERE o.status = 'delivered'
      AND (da.delivered_at AT TIME ZONE v_period.timezone)::date >= v_period.period_start
      AND (da.delivered_at AT TIME ZONE v_period.timezone)::date < v_period.period_end
    ORDER BY o.id FOR UPDATE OF o;

    WITH eligible AS (
        SELECT o.id AS order_id, o.sales_employee_id AS employee_id, ecp.plan_id,
               MIN(da.delivered_at) AS delivered_at,
               SUM(oi.line_total)::numeric(12,2) AS sales_base
        FROM public.orders AS o
        JOIN public.delivery_attempts AS da ON da.order_id = o.id AND da.status = 'delivered'
        JOIN public.order_items AS oi ON oi.order_id = o.id
        JOIN public.employee_commission_plans AS ecp
          ON ecp.employee_id = o.sales_employee_id
         AND ecp.starts_on <= (da.delivered_at AT TIME ZONE v_period.timezone)::date
         AND (ecp.ends_on IS NULL OR ecp.ends_on > (da.delivered_at AT TIME ZONE v_period.timezone)::date)
        WHERE o.status = 'delivered'
          AND (da.delivered_at AT TIME ZONE v_period.timezone)::date >= v_period.period_start
          AND (da.delivered_at AT TIME ZONE v_period.timezone)::date < v_period.period_end
        GROUP BY o.id, o.sales_employee_id, ecp.plan_id
    ), rolling AS (
        SELECT e.*,
               SUM(e.sales_base) OVER (
                   PARTITION BY e.employee_id, e.plan_id
                   ORDER BY e.delivered_at, e.order_id
                   ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
               ) AS cumulative_after
        FROM eligible AS e
    ), computed AS (
        SELECT r.order_id, r.employee_id, r.plan_id, r.sales_base,
               COALESCE(SUM(slice.sales_slice), 0)::numeric(12,2) AS covered_sales,
               round(COALESCE(SUM(slice.sales_slice * slice.rate_percent / 100), 0), 2)::numeric(12,2) AS commission_amount,
               CASE WHEN r.sales_base = 0 THEN 0
                    ELSE round((COALESCE(SUM(slice.sales_slice * slice.rate_percent / 100), 0) / r.sales_base) * 100, 4)
               END::numeric(7,4) AS rate_snapshot_percent,
               COALESCE(jsonb_agg(jsonb_build_object(
                   'tier_number', slice.tier_number,
                   'sales_slice', slice.sales_slice,
                   'rate_percent', slice.rate_percent
               ) ORDER BY slice.tier_number) FILTER (WHERE slice.tier_number IS NOT NULL), '[]'::jsonb) AS tier_snapshot
        FROM rolling AS r
        LEFT JOIN LATERAL (
            SELECT t.tier_number, t.rate_percent,
                   GREATEST(
                       LEAST(r.cumulative_after, COALESCE(t.upper_sales, r.cumulative_after))
                       - GREATEST(r.cumulative_after - r.sales_base, t.lower_sales),
                       0
                   )::numeric(12,2) AS sales_slice
            FROM public.commission_plan_tiers AS t
            WHERE t.plan_id = r.plan_id
              AND t.lower_sales < r.cumulative_after
              AND COALESCE(t.upper_sales, r.cumulative_after) > r.cumulative_after - r.sales_base
        ) AS slice ON true
        GROUP BY r.order_id, r.employee_id, r.plan_id, r.sales_base, r.cumulative_after
    )
    INSERT INTO public.commission_entries (
        period_id, order_id, employee_id, plan_id, entry_type, currency_code, sales_base,
        commission_amount, rate_snapshot_percent, tier_snapshot, created_by_employee_id
    )
    SELECT p_period_id, c.order_id, c.employee_id, c.plan_id, 'sale', v_period.currency_code, c.sales_base,
           c.commission_amount, c.rate_snapshot_percent, c.tier_snapshot, v_owner_id
    FROM computed AS c
    WHERE c.covered_sales = c.sales_base;

    GET DIAGNOSTICS v_count = ROW_COUNT;
    IF EXISTS (
        WITH eligible AS (
            SELECT o.id AS order_id, o.sales_employee_id AS employee_id, ecp.plan_id,
                   MIN(da.delivered_at) AS delivered_at,
                   SUM(oi.line_total)::numeric(12,2) AS sales_base
            FROM public.orders AS o
            JOIN public.delivery_attempts AS da ON da.order_id = o.id AND da.status = 'delivered'
            JOIN public.order_items AS oi ON oi.order_id = o.id
            JOIN public.employee_commission_plans AS ecp
              ON ecp.employee_id = o.sales_employee_id
             AND ecp.starts_on <= (da.delivered_at AT TIME ZONE v_period.timezone)::date
             AND (ecp.ends_on IS NULL OR ecp.ends_on > (da.delivered_at AT TIME ZONE v_period.timezone)::date)
            WHERE o.status = 'delivered'
              AND (da.delivered_at AT TIME ZONE v_period.timezone)::date >= v_period.period_start
              AND (da.delivered_at AT TIME ZONE v_period.timezone)::date < v_period.period_end
            GROUP BY o.id, o.sales_employee_id, ecp.plan_id
        ), rolling AS (
            SELECT e.*, SUM(e.sales_base) OVER (
                PARTITION BY e.employee_id, e.plan_id ORDER BY e.delivered_at, e.order_id
                ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
            ) AS cumulative_after
            FROM eligible AS e
        )
        SELECT 1 FROM rolling AS r
        WHERE NOT EXISTS (
            SELECT 1 FROM public.commission_entries AS ce
            WHERE ce.period_id = p_period_id AND ce.order_id = r.order_id
              AND ce.employee_id = r.employee_id AND ce.entry_type = 'sale'
        )
    ) THEN
        RAISE EXCEPTION 'Commission tiers do not cover all progressive sales in this period' USING ERRCODE = '23514';
    END IF;

    UPDATE public.commission_periods
    SET status = 'calculated', calculated_at = now(), calculated_by_employee_id = v_owner_id
    WHERE id = p_period_id;
    RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION public.approve_commission_period(p_period_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_owner_id uuid := public.require_active_owner_employee_id();
    v_status text;
BEGIN
    SELECT status INTO v_status FROM public.commission_periods WHERE id = p_period_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Commission period not found' USING ERRCODE = 'P0002'; END IF;
    IF v_status <> 'calculated' THEN RAISE EXCEPTION 'Only a calculated period can be approved' USING ERRCODE = '23514'; END IF;
    UPDATE public.commission_periods
    SET status = 'approved', approved_at = now(), approved_by_employee_id = v_owner_id
    WHERE id = p_period_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.reverse_commission_entry(
    p_entry_id uuid, p_reversal_period_id uuid, p_reason_code text, p_explanation text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_owner_id uuid := public.require_active_owner_employee_id();
    v_original public.commission_entries%ROWTYPE;
    v_source_status text;
    v_target public.commission_periods%ROWTYPE;
    v_id uuid;
BEGIN
    SELECT ce.* INTO v_original
    FROM public.commission_entries AS ce
    WHERE ce.id = p_entry_id FOR UPDATE;
    SELECT cp.status INTO v_source_status
    FROM public.commission_periods AS cp
    WHERE cp.id = v_original.period_id FOR UPDATE;
    IF NOT FOUND OR v_original.entry_type <> 'sale' OR v_source_status <> 'approved' THEN
        RAISE EXCEPTION 'Only an approved sale entry can be reversed' USING ERRCODE = '23514';
    END IF;
    IF v_original.commission_amount <= 0 THEN
        RAISE EXCEPTION 'A zero-value entry cannot be reversed' USING ERRCODE = '23514';
    END IF;
    IF p_reason_code IS NULL OR p_reason_code NOT IN ('calculation_error', 'plan_error', 'attribution_error', 'duplicate_entry')
       OR btrim(COALESCE(p_explanation, '')) = '' THEN
        RAISE EXCEPTION 'A permitted reversal reason and explanation are required' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_target FROM public.commission_periods WHERE id = p_reversal_period_id FOR UPDATE;
    IF NOT FOUND OR v_target.status <> 'open' OR v_target.period_start <= (
        SELECT period_start FROM public.commission_periods WHERE id = v_original.period_id
    ) THEN
        RAISE EXCEPTION 'Choose a later open period for the reversal' USING ERRCODE = '23514';
    END IF;
    INSERT INTO public.commission_entries (
        period_id, order_id, employee_id, plan_id, entry_type, currency_code, sales_base,
        commission_amount, rate_snapshot_percent, tier_snapshot, reversal_of_entry_id,
        reversal_reason_code, reversal_explanation, created_by_employee_id
    ) VALUES (
        p_reversal_period_id, v_original.order_id, v_original.employee_id, v_original.plan_id,
        'reversal', v_original.currency_code, v_original.sales_base, -v_original.commission_amount,
        v_original.rate_snapshot_percent, v_original.tier_snapshot, v_original.id,
        p_reason_code, btrim(p_explanation), v_owner_id
    ) RETURNING id INTO v_id;
    RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.log_commission_export_request(p_period_id uuid, p_format text)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_employee_id uuid := public.current_employee_id();
    v_id bigint;
BEGIN
    IF v_employee_id IS NULL OR public.current_employee_role() NOT IN ('owner', 'sales_manager', 'sales_agent') THEN
        RAISE EXCEPTION 'This employee cannot export commission data' USING ERRCODE = '42501';
    END IF;
    IF p_format IS NULL OR p_format NOT IN ('csv', 'xlsx') OR NOT public.can_read_commission_period(p_period_id) THEN
        RAISE EXCEPTION 'The selected export is not available' USING ERRCODE = '42501';
    END IF;
    INSERT INTO public.audit_events (
        entity_type, entity_id, operation, changed_fields, actor_employee_id,
        actor_type, actor_source, metadata
    ) VALUES (
        'commission_export', p_period_id::text, 'export', ARRAY['format'],
        v_employee_id, 'employee', 'appsmith', jsonb_build_object('period_id', p_period_id, 'format', p_format)
    ) RETURNING id INTO v_id;
    RETURN v_id;
END;
$$;

-- Public/anonymous roles must never execute privileged helpers or commission RPCs.
REVOKE ALL ON FUNCTION public.guard_employee_reporting_cycle() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.guard_order_sales_employee() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.guard_commission_tier_overlap() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.guard_employee_commission_plan_overlap() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.guard_commission_period() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.guard_commission_entry() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.write_audit_event() FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.current_employee_role() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_current_owner() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.employee_in_current_scope(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.employee_can_access_request(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.employee_can_access_customer(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.employee_can_access_conversation(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.employee_can_access_order(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.employee_can_access_task(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.employee_can_access_activity(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_read_commission_employee(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_read_commission_period(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.current_employee_role(), public.is_current_owner(),
    public.employee_in_current_scope(uuid), public.employee_can_access_request(uuid),
    public.employee_can_access_customer(uuid), public.employee_can_access_conversation(uuid),
    public.employee_can_access_order(uuid), public.employee_can_access_task(uuid),
    public.employee_can_access_activity(uuid), public.can_read_commission_employee(uuid),
    public.can_read_commission_period(uuid) TO authenticated;

REVOKE ALL ON FUNCTION public.create_commission_plan(text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.set_commission_plan_tier(uuid, integer, numeric, numeric, numeric) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.set_commission_plan_active(uuid, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.assign_employee_commission_plan(uuid, uuid, date, date) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.create_commission_period(date) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.set_sales_target(uuid, uuid, numeric) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.calculate_commission_period(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.approve_commission_period(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.reverse_commission_entry(uuid, uuid, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.log_commission_export_request(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_commission_plan(text, text),
    public.set_commission_plan_tier(uuid, integer, numeric, numeric, numeric),
    public.set_commission_plan_active(uuid, boolean),
    public.assign_employee_commission_plan(uuid, uuid, date, date),
    public.create_commission_period(date), public.set_sales_target(uuid, uuid, numeric),
    public.calculate_commission_period(uuid), public.approve_commission_period(uuid),
    public.reverse_commission_entry(uuid, uuid, text, text),
    public.log_commission_export_request(uuid, text) TO authenticated;

CREATE TRIGGER audit_commission_plans AFTER INSERT OR UPDATE OR DELETE ON public.commission_plans
FOR EACH ROW EXECUTE FUNCTION public.write_audit_event();
CREATE TRIGGER audit_commission_plan_tiers AFTER INSERT OR UPDATE OR DELETE ON public.commission_plan_tiers
FOR EACH ROW EXECUTE FUNCTION public.write_audit_event();
CREATE TRIGGER audit_employee_commission_plans AFTER INSERT OR UPDATE OR DELETE ON public.employee_commission_plans
FOR EACH ROW EXECUTE FUNCTION public.write_audit_event();
CREATE TRIGGER audit_commission_periods AFTER INSERT OR UPDATE OR DELETE ON public.commission_periods
FOR EACH ROW EXECUTE FUNCTION public.write_audit_event();
CREATE TRIGGER audit_sales_targets AFTER INSERT OR UPDATE OR DELETE ON public.sales_targets
FOR EACH ROW EXECUTE FUNCTION public.write_audit_event();
CREATE TRIGGER audit_commission_entries AFTER INSERT OR UPDATE OR DELETE ON public.commission_entries
FOR EACH ROW EXECUTE FUNCTION public.write_audit_event();

COMMIT;
