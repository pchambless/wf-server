CREATE OR REPLACE FUNCTION whatsfresh.api_workers()
 RETURNS TABLE(id integer, account_id integer, account text, name text)
 LANGUAGE sql
 STABLE
AS $function$
  -- Context-store values passed to the stateless body (task 984). Kept for callers not yet passing them; old order.
  SELECT id, account_id, account, name
  FROM whatsfresh.tf_workers(whatsfresh.c_getval('account_id')::integer, NULL)
  ORDER BY id
$function$
;

