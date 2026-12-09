CREATE OR REPLACE FUNCTION whatsfresh.api_ingredients()
 RETURNS TABLE(id integer, account_id integer, account text, name text, ingredient_type_id integer, ingredient_type text, description text, code text, grams_per_ounce integer, default_measure_id integer, default_measure text, default_location_id integer, default_location text)
 LANGUAGE sql
 STABLE
AS $function$
  -- Context-store values passed to the stateless body (task 979). Kept for callers not yet passing them; old order.
  SELECT * FROM whatsfresh.tf_ingredients(whatsfresh.c_getval('account_id')::integer, whatsfresh.c_getval('ingredient_id')::integer, whatsfresh.c_getval('ingredient_type_id')::integer)
  ORDER BY id
$function$
;

