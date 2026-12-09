CREATE OR REPLACE FUNCTION whatsfresh.tf_ingredient_recipes(p_account_id integer, p_ingredient_type_id integer, p_ingredient_id integer DEFAULT NULL::integer)
 RETURNS TABLE(ingredient_id integer, ingredient text, ingredient_type text, last_bought date, product_id integer, product text, product_line text, product_line_id integer, product_active boolean, qty_meas text, last_made date)
 LANGUAGE sql
 STABLE
AS $function$
  -- Task 1023: which products' recipes use each active ingredient, active products and inactive ones (a soft-deleted
  -- product is inactive). One ingredient type (Rpt: Which Recipes on Ingredient Types) or one ingredient (on
  -- Ingredients); with neither, no rows. One row per ingredient and product; an ingredient in no recipe gives one row
  -- with product NULL. Removed recipe lines (product_recipes.deleted_at) do not count. last_bought = latest
  -- ingredient batch, last_made = latest product batch. No ORDER BY: callers order.
  SELECT i.id, i.name, i.ingredient_type, lb.last_bought,
         p.id, p.name::text, pt.name::text, p.entity_type_id, CASE WHEN p.id IS NOT NULL THEN p.deleted_at IS NULL END,
         CASE WHEN coalesce(r.quantity, 0) = 0 THEN '' ELSE concat_ws(' ', trim_scale(r.quantity)::text, nullif(m.name, '-')) END,
         lm.last_made
    FROM whatsfresh.tf_ingredients(p_account_id, p_ingredient_id, p_ingredient_type_id) i
    LEFT JOIN LATERAL (SELECT max(b.event_date) AS last_bought FROM whatsfresh.batches b
                        WHERE b.entity_id = i.id AND b.deleted_at IS NULL) lb ON true
    LEFT JOIN whatsfresh.product_recipes r ON r.ingredient_id = i.id AND r.deleted_at IS NULL
    LEFT JOIN whatsfresh.entities p ON p.id = r.product_id AND p.entity_kind = 'Prod' AND p.account_id IN (p_account_id, 0)
    LEFT JOIN whatsfresh.entity_types pt ON pt.id = p.entity_type_id
    LEFT JOIN whatsfresh.measures m ON m.id = r.measure_id
    LEFT JOIN LATERAL (SELECT max(b.event_date) AS last_made FROM whatsfresh.batches b
                        WHERE b.entity_id = p.id AND b.deleted_at IS NULL) lm ON true
   WHERE (p_ingredient_type_id IS NOT NULL OR p_ingredient_id IS NOT NULL)
     AND (p_ingredient_id IS NULL OR i.id = p_ingredient_id)  -- tf_ingredients only keeps it when inactive; this narrows to it
     AND (r.id IS NULL OR p.id IS NOT NULL)
$function$
;

