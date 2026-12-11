CREATE OR REPLACE FUNCTION whatsfresh.tf_accounts(p_account_id integer, p_include_deleted boolean DEFAULT false)
 RETURNS TABLE(id integer, name text, description text, street_address text, city text, state_code text, zip_code text, company_code text, url text, payment_customer_code text, payment_subscription_code text, deleted_at timestamp without time zone)
 LANGUAGE sql
 STABLE
AS $function$
  -- Task 1045: accounts for the admin pages (access check is the page role). p_account_id = the selected account,
  -- kept when soft-deleted. p_include_deleted = true for the maintenance grid. No ORDER BY.
  SELECT a.id, a.name::text, a.description::text, a.street_address::text, a.city::text, a.state_code::text,
         a.zip_code::text, a.company_code::text, a.url::text, a.payment_customer_code::text,
         a.payment_subscription_code::text, a.deleted_at
  FROM whatsfresh.accounts a
  WHERE p_include_deleted OR a.deleted_at IS NULL OR a.id = p_account_id
$function$
;

