CREATE OR REPLACE FUNCTION whatsfresh.tf_ingredient_types(p_account_id integer, p_ingredient_type_id integer, p_include_deleted boolean DEFAULT false)
 RETURNS TABLE(id integer, account_id integer, account text, name text, description text, deleted_at timestamp without time zone, used_for text)
 LANGUAGE sql
 STABLE
AS $function$
  -- Ingredient types of one account plus the shared account 0 (task 979, stateless Stage 2; body was
  -- api_ingredient_types). p_ingredient_type_id = the selected type, kept when soft-deleted. No ORDER BY.
  -- Task 987 (guidance 47): returns deleted_at; p_include_deleted = true for the maintenance grid (restore toggle).
  -- Task 1166: returns used_for (Ingredient, Co-Pack or Resell).
  SELECT id, account_id, whatsfresh.f_account(account_id) as account, name, description, deleted_at, used_for
  FROM whatsfresh.entity_types
  WHERE entity_kind = 'Shop'
    AND (p_include_deleted
         OR deleted_at IS NULL
         OR id = p_ingredient_type_id
         OR id::text = current_setting('whatsfresh.dd_preserve_id', true))
    AND account_id IN (p_account_id, 0)
$function$
;

