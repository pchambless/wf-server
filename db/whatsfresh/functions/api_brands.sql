CREATE OR REPLACE FUNCTION whatsfresh.api_brands()
 RETURNS TABLE(id integer, account_id integer, batch_cnt integer, name text, url text, comments text)
 LANGUAGE sql
 STABLE
AS $function$
  -- Context-store values passed to the stateless body (task 984). Kept for callers not yet passing them; old order.
  SELECT id, account_id, batch_cnt, name, url, comments
  FROM whatsfresh.tf_brands(whatsfresh.c_getval('account_id')::int, whatsfresh.c_getval('brand_id')::int)
  ORDER BY batch_cnt DESC, name
$function$
;

