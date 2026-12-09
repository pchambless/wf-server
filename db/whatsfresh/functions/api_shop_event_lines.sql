CREATE OR REPLACE FUNCTION whatsfresh.api_shop_event_lines()
 RETURNS TABLE(line_kind text, item_id integer, batch_id integer, ingredient_id integer, ingredient text, batch_number text, qty_price text, total numeric, was_planned boolean)
 LANGUAGE sql
 STABLE
AS $function$
  -- The selected trip (context shop_event_id) of the caller's account (task 613); body in tf_shop_event_lines (task 972).
  -- Kept for callers not yet passing both themselves; old order kept: To buy first, then by ingredient and lot.
  SELECT * FROM whatsfresh.tf_shop_event_lines(whatsfresh.c_getval('account_id')::integer,
                                               whatsfresh.c_getval('shop_event_id')::integer)
  ORDER BY 1 DESC, 5, 6
$function$
;

