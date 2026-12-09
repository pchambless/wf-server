CREATE OR REPLACE FUNCTION whatsfresh.api_products()
 RETURNS TABLE(id integer, account_id integer, account text, name text, code text, product_type_id integer, product_type text, description text, recipe_quantity integer, qty_meas text, default_measure_id integer, default_measure text, best_by_days integer, default_location_id integer, default_location text, upc_item_reference text, upc_check_digit text)
 LANGUAGE sql
 STABLE
AS $function$
  -- The caller's account, product and product line from the context store; body in tf_products (task 978).
  -- Kept for callers not yet passing them themselves; old order kept.
  SELECT * FROM whatsfresh.tf_products(whatsfresh.c_getval('account_id')::integer,
                                       whatsfresh.c_getval('product_id')::integer,
                                       whatsfresh.c_getval('product_type_id')::integer)
  ORDER BY id
$function$
;

