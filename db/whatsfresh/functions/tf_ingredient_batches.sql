CREATE OR REPLACE FUNCTION whatsfresh.tf_ingredient_batches(p_account_id integer, p_ingredient_id integer)
 RETURNS TABLE(id integer, event_date text, batch_number text, qty_meas text, location text, best_by_date date, ingredient_id integer, measure_id integer, location_id integer)
 LANGUAGE sql
 STABLE
AS $function$
  -- The batches of one ingredient of one account (or the shared account 0); none gives one 'No Batches' row
  -- (task 979, stateless Stage 2; body was api_ingredient_batches). The ingredient comes from entities directly:
  -- api_ingredients() also filtered on the context ingredient_type_id. No ORDER BY.
  SELECT b.id, b.event_date::text, coalesce(b.batch_number, 'No Batches'), b.qty_measure,
         whatsfresh.f_location(b.location_id), b.best_by_date, b.entity_id, b.measure_id, b.location_id
  FROM whatsfresh.entities a
  LEFT JOIN whatsfresh.tf_batches(p_account_id) b ON a.id = b.entity_id AND b.entity_kind = 'Shop'
  WHERE a.entity_kind = 'Shop'
    AND a.id = p_ingredient_id
    AND a.account_id IN (p_account_id, 0)
$function$
;

