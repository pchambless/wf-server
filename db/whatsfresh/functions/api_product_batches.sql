CREATE OR REPLACE FUNCTION whatsfresh.api_product_batches()
 RETURNS TABLE(id integer, product_id integer, product_name text, event_date text, batch_number text, qty_measure text, location text, best_by_date date, comments text, location_id integer, measure_id integer, available boolean)
 LANGUAGE sql
 STABLE
AS $function$
  -- The caller's account and product from the context store; body in tf_product_batches (task 978).
  -- Kept for callers not yet passing them themselves (it had no ORDER BY).
  SELECT * FROM whatsfresh.tf_product_batches(whatsfresh.c_getval('account_id')::integer,
                                              whatsfresh.c_getval('product_id')::integer)
$function$
;

