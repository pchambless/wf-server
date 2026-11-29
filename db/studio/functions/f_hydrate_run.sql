CREATE OR REPLACE FUNCTION studio.f_hydrate_run(p_email text, p_hydrate text, p_overrides jsonb DEFAULT NULL::jsonb)
 RETURNS json
 LANGUAGE plpgsql
AS $function$
-- The one hydrate wrapper (task 950). hydrate-guide L01a and studio.f_hydrate_preview both run templates through it.
-- The caller's email is set before the hydrate runs, then the hydrate sees a CTE _ctx with the page context:
--   (SELECT c->>'batch_month' FROM _ctx)    -- read once (an InitPlan), never per row
-- A template that does not mention _ctx pays nothing: an unreferenced CTE is never run.
-- p_overrides (preview only) lays values over _ctx.c; it does not change what c_getval() reads.
DECLARE
  v_result json;
BEGIN
  PERFORM set_config('app.current_email', coalesce(p_email, ''), true);
  EXECUTE format(
    'WITH _ctx AS MATERIALIZED (SELECT whatsfresh.c_context() || coalesce($1, ''{}''::jsonb) AS c) '
    'SELECT json_agg(row_to_json(t)) FROM (%s) t', p_hydrate)
    INTO v_result USING p_overrides;
  RETURN v_result;
END
$function$
;

