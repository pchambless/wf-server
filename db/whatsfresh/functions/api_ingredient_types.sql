CREATE OR REPLACE FUNCTION whatsfresh.api_ingredient_types()
 RETURNS TABLE(id integer, account_id integer, account text, name text, description text)
 LANGUAGE sql
 STABLE
AS $function$
  -- Context-store values passed to the stateless body (task 979). Kept for callers not yet passing them; old order.
  -- Columns listed (task 987): the stateless body returns more columns than this wrapper does.
  SELECT id, account_id, account, name, description
  FROM whatsfresh.tf_ingredient_types(whatsfresh.c_getval('account_id')::integer, whatsfresh.c_getval('ingredient_type_id')::integer)
  ORDER BY id
$function$
;

