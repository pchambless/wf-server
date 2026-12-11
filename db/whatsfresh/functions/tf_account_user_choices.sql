CREATE OR REPLACE FUNCTION whatsfresh.tf_account_user_choices(p_account_id integer)
 RETURNS TABLE(user_id integer, user_name text, user_email text, account_id integer, last_login text, created text, first_name text, last_name text)
 LANGUAGE sql
 STABLE
AS $function$
  -- Live users who are not members of the account yet (Add user to account). Task 1045: account as a parameter,
  -- no ORDER BY (the template sorts by first_name, last_name and limits).
  SELECT u.id,
         (u.first_name || ' ' || u.last_name)::text,
         u.email::text,
         p_account_id,
         coalesce(to_char(u.last_login, 'YYYY-MM-DD'), chr(8212)),
         coalesce(to_char(u.created_at, 'YYYY-MM-DD'), chr(8212)),
         u.first_name::text, u.last_name::text
  FROM whatsfresh.users u
  WHERE u.deleted_at IS NULL
    AND NOT EXISTS (
      SELECT 1 FROM whatsfresh.accounts_users au
      WHERE au.user_id = u.id
        AND au.account_id = p_account_id
        AND au.deleted_at IS NULL
    )
$function$
;

