CREATE OR REPLACE FUNCTION whatsfresh.api_accounts_users()
 RETURNS TABLE(id integer, account_id integer, account text, user_id integer, user_name text, user_email text, is_owner integer, role_id integer)
 LANGUAGE sql
 STABLE
AS $function$
  -- Context-store values passed to the stateless body (task 979). Kept for callers not yet passing them; old order.
  SELECT * FROM whatsfresh.tf_accounts_users(whatsfresh.c_getval('account_id')::integer)
  ORDER BY id
$function$
;

