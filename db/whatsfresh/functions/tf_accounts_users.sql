CREATE OR REPLACE FUNCTION whatsfresh.tf_accounts_users(p_account_id integer)
 RETURNS TABLE(id integer, account_id integer, account text, user_id integer, user_name text, user_email text, is_owner integer, role_id integer)
 LANGUAGE sql
 STABLE
AS $function$
  -- The users of one account (plus the shared account 0) (task 979, stateless Stage 2; body was
  -- api_accounts_users). No ORDER BY.
  SELECT a.id, a.account_id, whatsfresh.f_account(a.account_id) as account, a.user_id,
         whatsfresh.f_user_name(a.user_id)::text, b.email::text, a.is_owner, b.role
  FROM whatsfresh.accounts_users a
  JOIN whatsfresh.users b ON a.user_id = b.id
  JOIN whatsfresh.accounts c ON c.id = a.account_id
  WHERE c.deleted_at IS NULL
    AND a.deleted_at IS NULL
    AND a.account_id IN (p_account_id, 0)
$function$
;

