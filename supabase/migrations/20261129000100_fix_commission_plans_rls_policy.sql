-- Fix unqualified `id` reference in `commission_plans_read_scope` RLS policy.
-- Inside `EXISTS (SELECT 1 FROM public.employee_commission_plans AS ecp ...)`,
-- `ecp.plan_id = id` resolved `id` to `ecp.id` instead of `public.commission_plans.id`.

DROP POLICY IF EXISTS commission_plans_read_scope ON public.commission_plans;

CREATE POLICY commission_plans_read_scope ON public.commission_plans
FOR SELECT TO authenticated USING (
    public.is_current_owner() OR EXISTS (
        SELECT 1 FROM public.employee_commission_plans AS ecp
        WHERE ecp.plan_id = public.commission_plans.id
          AND public.can_read_commission_employee(ecp.employee_id)
    )
);
