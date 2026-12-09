CREATE OR REPLACE FUNCTION whatsfresh.api_product_recipes()
 RETURNS TABLE(id integer, account_id integer, product_id integer, product text, ingredient_id integer, ingredient text, qty_meas text, measure_id integer, measure text, ingredient_order integer, quantity numeric, comments text)
 LANGUAGE sql
 STABLE
AS $function$
  -- The caller's account, product and selected recipe row from the context store; body in tf_product_recipes
  -- (task 976). Kept for callers not yet passing them themselves; old order, with ties now by ingredient name.
  -- Columns listed (task 989): the stateless body returns more columns than this wrapper does.
  SELECT id, account_id, product_id, product, ingredient_id, ingredient, qty_meas, measure_id, measure,
         ingredient_order, quantity, comments
  FROM whatsfresh.tf_product_recipes(whatsfresh.c_getval('account_id')::integer,
                                     whatsfresh.c_getval('product_id')::integer,
                                     whatsfresh.c_getval('recipe_id')::integer)
  ORDER BY ingredient_order, ingredient
$function$
;

