CREATE OR REPLACE FUNCTION whatsfresh.api_ingredient_batches()
 RETURNS TABLE(id integer, event_date text, batch_number text, qty_meas text, location text, best_by_date date, ingredient_id integer, measure_id integer, location_id integer)
 LANGUAGE sql
 STABLE
AS $function$
  -- Context-store values passed to the stateless body (task 979). Kept for callers not yet passing them; old order.
  SELECT * FROM whatsfresh.tf_ingredient_batches(whatsfresh.c_getval('account_id')::integer, whatsfresh.c_getval('ingredient_id')::integer)
  ORDER BY batch_number
$function$
;

