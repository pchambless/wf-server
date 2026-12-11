CREATE OR REPLACE FUNCTION whatsfresh.tf_users(p_user_id integer, p_include_deleted boolean DEFAULT false)
 RETURNS TABLE(id integer, email text, first_name text, last_name text, role integer, default_account_id integer, last_login timestamp without time zone, created_at timestamp without time zone, deleted_at timestamp without time zone)
 LANGUAGE sql
 STABLE
AS $function$
  -- Task 1045: users across all accounts, for the admin pages (their access check is the page role, not an account).
  -- p_user_id = the selected user, kept when soft-deleted. p_include_deleted = true for the maintenance grid.
  -- No password or token columns. No ORDER BY.
  SELECT u.id, u.email::text, u.first_name::text, u.last_name::text, u.role, u.default_account_id,
         u.last_login, u.created_at, u.deleted_at
  FROM whatsfresh.users u
  WHERE p_include_deleted OR u.deleted_at IS NULL OR u.id = p_user_id
$function$
;

