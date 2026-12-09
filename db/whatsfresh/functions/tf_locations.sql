CREATE OR REPLACE FUNCTION whatsfresh.tf_locations(p_account_id integer, p_location_id integer, p_include_deleted boolean DEFAULT false)
 RETURNS TABLE(id integer, account_id integer, account text, name text, contact_name text, contact_phone text, contact_email text, comments text, street_address text, city text, state_code text, zip_code text, deleted_at timestamp without time zone, is_supplier boolean, is_customer boolean, is_kitchen boolean)
 LANGUAGE sql
 STABLE
AS $function$
  -- Locations of one account plus the shared account 0 (task 979, stateless Stage 2; body was api_locations).
  -- p_location_id = the selected location, kept when soft-deleted. No ORDER BY.
  -- Task 983 (guidance 47): the full row plus deleted_at, so grids and forms read locations through here.
  -- p_include_deleted = true returns soft-deleted rows too (maintenance grid with the restore toggle).
  -- Task 1005: the role flags; each dropdown filters on its own (plus the row already chosen).
  SELECT id, account_id, whatsfresh.f_account(account_id) as account,
         name, contact_name, contact_phone, contact_email, comments,
         street_address, city, state_code, zip_code, deleted_at,
         is_supplier, is_customer, is_kitchen
  FROM whatsfresh.locations
  WHERE (p_include_deleted
         OR deleted_at IS NULL
         OR id = p_location_id
         OR id::text = current_setting('whatsfresh.dd_preserve_id', true))
    AND account_id IN (p_account_id, 0)
$function$
;

