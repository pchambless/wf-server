CREATE OR REPLACE FUNCTION whatsfresh.tf_ingredients(p_account_id integer, p_ingredient_id integer, p_ingredient_type_id integer)
 RETURNS TABLE(id integer, account_id integer, account text, name text, ingredient_type_id integer, ingredient_type text, description text, code text, grams_per_ounce integer, default_measure_id integer, default_measure text, default_location_id integer, default_location text)
 LANGUAGE sql
 STABLE
AS $function$
  -- Ingredients of one account plus the shared account 0 (task 979, stateless Stage 2; body was api_ingredients).
  -- p_ingredient_id = the selected ingredient, kept when soft-deleted; p_ingredient_type_id NULL = all types.
  -- Templates that look up one ingredient by id pass NULL for the type. No ORDER BY.
  SELECT id, account_id, whatsfresh.f_account(account_id) as account, name,
         entity_type_id AS ingredient_type_id, whatsfresh.f_ingredient_type(id) as ingredient_type,
         description, code, grams_per_ounce,
         default_measure_id, whatsfresh.f_measure(default_measure_id),
         default_location_id, whatsfresh.f_location(default_location_id)
  FROM whatsfresh.entities
  WHERE entity_kind = 'Shop'
    AND (deleted_at IS NULL
         OR id = p_ingredient_id
         OR id::text = current_setting('whatsfresh.dd_preserve_id', true))
    AND account_id IN (p_account_id, 0)
    AND (p_ingredient_type_id IS NULL OR entity_type_id = p_ingredient_type_id)
$function$
;

