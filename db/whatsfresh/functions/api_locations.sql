CREATE OR REPLACE FUNCTION whatsfresh.api_locations()
 RETURNS TABLE(id integer, account_id integer, account text, name text, contact_name text, contact_phone text, contact_email text, comments text)
 LANGUAGE sql
 STABLE
AS $function$
  -- Context-store values passed to the stateless body (task 979). Kept for callers not yet passing them; old order.
  -- Columns listed (task 983): the stateless body returns more columns than this wrapper does.
  SELECT id, account_id, account, name, contact_name, contact_phone, contact_email, comments
  FROM whatsfresh.tf_locations(whatsfresh.c_getval('account_id')::integer, whatsfresh.c_getval('location_id')::integer)
  ORDER BY id
$function$
;

