CREATE OR REPLACE FUNCTION whatsfresh.api_lineage()
 RETURNS TABLE(id integer, account_id integer, account text, event_type text, batch_ratio numeric, srce_batch_id integer, srce_entity_type_id integer, srce_entity_id integer, srce_entity_name text, srce_batch_number text, srce_batch_qty numeric, srce_recipe_qty numeric, recipe_meas text, recipe_theory_qty numeric, srce_lot_code text, srce_qty_measure text, srce_date text, srce_location text, srce_batch_key text, srce_brand text, trgt_batch_id integer, trgt_entity_type_id integer, trgt_entity_id integer, trgt_entity_name text, trgt_batch_number text, trgt_batch_qty numeric, trgt_lot_code text, trgt_qty_measure text, trgt_date text, trgt_location text, trgt_batch_key text, trgt_brand text, comments text)
 LANGUAGE sql
 STABLE
AS $function$
  -- The caller's account from the context store (task 959): kept for templates not yet passing it themselves.
  SELECT * FROM whatsfresh.tf_lineage(whatsfresh.c_getval('account_id')::integer)
$function$
;

