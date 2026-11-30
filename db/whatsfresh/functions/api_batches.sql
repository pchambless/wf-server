CREATE OR REPLACE FUNCTION whatsfresh.api_batches()
 RETURNS TABLE(id integer, account_id integer, account text, entity_kind text, entity_id integer, entity_type_id integer, entity_type text, entity_name text, fsma_lot_code text, batch_number text, recipe_qty integer, batch_qty numeric, batch_ratio numeric, event_date date, measure_id integer, measure text, qty_measure text, location_id integer, location text, lot_number text, unit_quantity numeric, unit_price numeric, total numeric, brand_id integer, brand text, batch_event_key text, best_by_date date, comments text, available boolean, qty_price text)
 LANGUAGE sql
 STABLE
AS $function$
  -- The caller's account from the context store (task 956): kept for templates not yet passing it themselves.
  -- Newest first, as before tf_batches dropped its ORDER BY (task 959).
  SELECT * FROM whatsfresh.tf_batches(whatsfresh.c_getval('account_id')::integer) ORDER BY event_date DESC
$function$
;

