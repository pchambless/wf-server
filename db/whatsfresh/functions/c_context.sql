CREATE OR REPLACE FUNCTION whatsfresh.c_context()
 RETURNS jsonb
 LANGUAGE sql
 STABLE
AS $function$
  -- The caller's whole page context in one read (task 950, stateless Stage 0): what whatsfresh.c_getval(x) returns
  -- for every x, as one jsonb object. account_id comes from c_getval itself, so its default-account fallback and
  -- access rule (tasks 697, 840) stay in one place.
  SELECT coalesce((SELECT context FROM whatsfresh.api_context_store(current_setting('app.current_email', true))), '{}'::jsonb)
      || jsonb_strip_nulls(jsonb_build_object('account_id', whatsfresh.c_getval('account_id')))
$function$
;

