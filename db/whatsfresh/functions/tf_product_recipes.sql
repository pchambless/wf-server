CREATE OR REPLACE FUNCTION whatsfresh.tf_product_recipes(p_account_id integer, p_product_id integer, p_recipe_id integer, p_include_deleted boolean DEFAULT false)
 RETURNS TABLE(id integer, account_id integer, product_id integer, product text, ingredient_id integer, ingredient text, qty_meas text, measure_id integer, measure text, ingredient_order integer, quantity numeric, comments text, deleted_at timestamp without time zone)
 LANGUAGE sql
 STABLE
AS $function$
  -- The recipe rows of one product of one account (or the shared account 0) (task 976, stateless Stage 2; body was
  -- api_product_recipes). p_recipe_id = the selected row, kept when soft-deleted. A product with no rows gives one
  -- 'No Ingredients' row. The product comes from entities directly: api_products() also filtered on the context
  -- product_type_id, which hid the recipe when the selected product line did not match. No ORDER BY: callers order.
  -- Task 989 (guidance 47): returns deleted_at; p_include_deleted = true for the maintenance grid (restore toggle).
  SELECT a.id,
         b.account_id,
         a.product_id,  -- NULL on the 'No Ingredients' row, as before (the batch worksheet matches on it)
         concat(b.name, ' (', whatsfresh.f_product_type(b.id), ')'),
         a.ingredient_id,
         CASE WHEN a.ingredient_id IS NULL THEN 'No Ingredients' ELSE whatsfresh.f_ingredient(a.ingredient_id) END,
         concat(a.quantity, ' ', whatsfresh.f_measure(a.measure_id)),
         a.measure_id,
         whatsfresh.f_measure(a.measure_id),
         a.ingredient_order,
         a.quantity,
         a.comments,
         a.deleted_at
  FROM whatsfresh.entities b
  LEFT JOIN whatsfresh.product_recipes a ON a.product_id = b.id
  WHERE b.entity_kind = 'Prod'
    AND b.id = p_product_id
    AND b.account_id IN (p_account_id, 0)
    AND (p_include_deleted OR a.deleted_at IS NULL OR a.id = p_recipe_id)
$function$
;

