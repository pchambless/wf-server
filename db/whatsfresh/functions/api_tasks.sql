CREATE OR REPLACE FUNCTION whatsfresh.api_tasks()
 RETURNS TABLE(id integer, account_id integer, account text, name text, ordr integer, product_type_id integer, product_type text, description text)
 LANGUAGE sql
 STABLE
AS $function$
  -- Context-store values passed to the stateless body (task 984). Kept for callers not yet passing them; old order.
  -- Old behaviour kept: no product line in context = no rows.
  SELECT id, account_id, account, name, ordr, product_type_id, product_type, description
  FROM whatsfresh.tf_tasks(whatsfresh.c_getval('account_id')::integer, NULL, whatsfresh.c_getval('product_type_id')::int)
  WHERE whatsfresh.c_getval('product_type_id') IS NOT NULL
    AND deleted_at IS NULL
  ORDER BY ordr
$function$
;

