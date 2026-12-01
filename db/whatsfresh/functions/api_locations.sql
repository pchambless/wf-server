CREATE OR REPLACE FUNCTION whatsfresh.api_locations()
 RETURNS TABLE(id integer, account_id integer, account text, name text, contact_name text, contact_phone text, contact_email text, comments text)
 LANGUAGE sql
 STABLE
AS $function$
  -- Context-store values passed to the stateless body (task 979). Kept for callers not yet passing them; old order.
  SELECT * FROM whatsfresh.tf_locations(whatsfresh.c_getval('account_id')::integer, whatsfresh.c_getval('location_id')::integer)
  ORDER BY id
$function$
;
