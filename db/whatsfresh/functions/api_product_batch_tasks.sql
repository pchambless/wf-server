CREATE OR REPLACE FUNCTION whatsfresh.api_product_batch_tasks()
 RETURNS TABLE(id integer, product_type_id integer, batch_id integer, batch_number text, task_id integer, task text, ordr integer, comments text, workers text, measure_value numeric)
 LANGUAGE sql
 STABLE
AS $function$
  -- The caller's account and selected product batch from the context store; body in tf_product_batch_tasks
  -- (task 977). Kept for callers not yet passing them themselves; old order, ties by task id.
  SELECT * FROM whatsfresh.tf_product_batch_tasks(whatsfresh.c_getval('account_id')::integer,
                                                  whatsfresh.c_getval('product_batch_id')::integer)
  ORDER BY ordr, task_id
$function$
;

