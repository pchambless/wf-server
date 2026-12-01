CREATE OR REPLACE FUNCTION whatsfresh.tf_locations(p_account_id integer, p_location_id integer)
 RETURNS TABLE(id integer, account_id integer, account text, name text, contact_name text, contact_phone text, contact_email text, comments text)
 LANGUAGE sql
 STABLE
AS $function$
  -- Locations of one account plus the shared account 0 (task 979, stateless Stage 2; body was api_locations).
  -- p_location_id = the selected location, kept when soft-deleted. No ORDER BY.
  SELECT id, account_id, whatsfresh.f_account(account_id) as account,
         name, contact_name, contact_phone, contact_email, comments
  FROM whatsfresh.locations
  WHERE (deleted_at IS NULL
         OR id = p_location_id
         OR id::text = current_setting('whatsfresh.dd_preserve_id', true))
    AND account_id IN (p_account_id, 0)
$function$
;
