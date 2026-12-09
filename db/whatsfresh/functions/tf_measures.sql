CREATE OR REPLACE FUNCTION whatsfresh.tf_measures(p_account_id integer, p_measure_id integer, p_include_deleted boolean DEFAULT false)
 RETURNS TABLE(id integer, account_id integer, account text, name text, abbrev text, deleted_at timestamp without time zone)
 LANGUAGE sql
 STABLE
AS $function$
  -- Measures of one account plus the shared account 0 (task 984, stateless Stage 2, guidance 47; body was api_measures).
  -- p_measure_id = the selected measure, kept when soft-deleted. p_include_deleted = true for the maintenance grid.
  -- No ORDER BY.
  SELECT id, account_id, whatsfresh.f_account(account_id) AS account,
         name, abbrev, deleted_at
  FROM whatsfresh.measures
  WHERE (p_include_deleted
         OR deleted_at IS NULL
         OR id = p_measure_id
         OR id::text = current_setting('whatsfresh.dd_preserve_id', true))
    AND account_id IN (p_account_id, 0)
$function$
;

