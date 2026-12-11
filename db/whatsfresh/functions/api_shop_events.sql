CREATE OR REPLACE FUNCTION whatsfresh.api_shop_events()
 RETURNS TABLE(id integer, event_date date, location_id integer, location text, planned_count integer, bought_count integer, label text)
 LANGUAGE sql
 STABLE
AS $function$
  -- Context-store value passed to the stateless body (task 1045). Kept for callers not yet passing it; old order.
  SELECT id, event_date, location_id, location, planned_count, bought_count, label
  FROM whatsfresh.tf_shop_events(whatsfresh.c_getval('account_id')::integer)
  ORDER BY event_date DESC, location
$function$
;

