CREATE OR REPLACE FUNCTION whatsfresh.api_measures()
 RETURNS TABLE(id integer, account_id integer, account text, name text, abbrev text)
 LANGUAGE sql
 STABLE
AS $function$
  -- Context-store values passed to the stateless body (task 984). Kept for callers not yet passing them; old order.
  SELECT id, account_id, account, name, abbrev
  FROM whatsfresh.tf_measures(whatsfresh.c_getval('account_id')::integer, whatsfresh.c_getval('measure_id')::int)
  ORDER BY id
$function$
;

