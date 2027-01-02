CREATE OR REPLACE FUNCTION whatsfresh.tf_batch_mapping_recipe(p_account_id integer, p_product_id integer, p_recipe_id integer, p_target_batch_id integer)
 RETURNS TABLE(ingredient_id integer, ingredient_order integer, ingredient text, qty_meas text, used_for text, mapped boolean, not_needed_reason text)
 LANGUAGE sql
 STABLE
AS $function$
  -- The recipe lines Batch Mapping shows for one product batch. An inactive line shows only when the batch has a
  -- mapping for that ingredient (task 823).
  -- not_needed_reason: once a Co-Pack or Resell ingredient is mapped to the batch, the ordinary ingredients that
  -- are not mapped are not needed ('co-packed' or 'resold'). Null for every other line, so a product
  -- with no such ingredient is never affected. Task 1205: that ingredient comes from its link to the product, not from
  -- the recipe. In a batch made in the maker's own kitchen it is the one not needed ('made here'). Packaging (jars, lids) neither sets this off nor is marked by it. No ORDER BY: callers order.
  WITH mapped_ingr AS (
    SELECT DISTINCT sb.entity_id
    FROM whatsfresh.lineage ln
    JOIN whatsfresh.batches sb ON sb.id = ln.source_batch_id
    JOIN whatsfresh.batches tb ON tb.id = ln.target_batch_id
    WHERE ln.target_batch_id = p_target_batch_id
      AND tb.entity_id = p_product_id   -- a batch left over from another product counts for nothing
      AND tb.account_id = p_account_id
  ), item AS (  -- linked to the product, or mapped to the batch already
    SELECT e.id FROM whatsfresh.entities e JOIN whatsfresh.entity_types t ON t.id = e.entity_type_id AND t.used_for IN ('Co-Pack', 'Resell')
     WHERE e.account_id = p_account_id AND e.entity_kind = 'Shop'
       AND ((e.product_id = p_product_id AND e.deleted_at IS NULL) OR e.id IN (SELECT m.entity_id FROM mapped_ingr m))
       AND NOT EXISTS (SELECT 1 FROM whatsfresh.product_recipes r WHERE r.product_id = p_product_id AND r.ingredient_id = e.id AND r.deleted_at IS NULL)
  ), recipe AS (
    SELECT i.id AS ingredient_id, 0 AS ingredient_order, whatsfresh.f_ingredient(i.id) AS ingredient, '' AS qty_meas FROM item i
    UNION ALL
    SELECT pr.ingredient_id, pr.ingredient_order, pr.ingredient, pr.qty_meas
    FROM whatsfresh.tf_product_recipes(p_account_id, p_product_id, p_recipe_id) pr
    WHERE pr.ingredient_id IS NOT NULL OR NOT EXISTS (SELECT 1 FROM item)   -- no 'No Ingredients' line next to a linked one
    UNION ALL
    SELECT i.ingredient_id, i.ingredient_order, whatsfresh.f_ingredient(i.ingredient_id), ''
    FROM (SELECT DISTINCT ON (pr.ingredient_id) pr.ingredient_id, pr.ingredient_order
            FROM whatsfresh.product_recipes pr
            JOIN whatsfresh.entities e ON e.id = pr.product_id
           WHERE pr.deleted_at IS NOT NULL
             AND pr.product_id = p_product_id
             AND e.entity_kind = 'Prod'
             AND e.account_id IN (p_account_id, 0)
           ORDER BY pr.ingredient_id, pr.deleted_at DESC) i
    WHERE i.ingredient_id IN (SELECT m.entity_id FROM mapped_ingr m)
      AND i.ingredient_id NOT IN (SELECT item.id FROM item)
      AND NOT EXISTS (SELECT 1 FROM whatsfresh.product_recipes a2
                       WHERE a2.product_id = p_product_id AND a2.ingredient_id = i.ingredient_id
                         AND a2.deleted_at IS NULL)
  ), lines AS (
    SELECT r.*, coalesce(et.used_for, 'Ingredient') AS used_for,
           EXISTS (SELECT 1 FROM mapped_ingr m WHERE m.entity_id = r.ingredient_id) AS is_mapped
    FROM recipe r
    LEFT JOIN whatsfresh.entities e ON e.id = r.ingredient_id
    LEFT JOIN whatsfresh.entity_types et ON et.id = e.entity_type_id
  )
  SELECT l.ingredient_id, l.ingredient_order, l.ingredient, l.qty_meas, l.used_for, l.is_mapped,
         CASE WHEN l.used_for = 'Ingredient' AND NOT l.is_mapped AND l.ingredient_id IS NOT NULL
              THEN (SELECT CASE min(d.used_for) WHEN 'Co-Pack' THEN 'co-packed' WHEN 'Resell' THEN 'resold' END
                      FROM lines d WHERE d.is_mapped AND d.used_for IN ('Co-Pack', 'Resell'))
              WHEN l.used_for IN ('Co-Pack', 'Resell') AND NOT l.is_mapped AND EXISTS (SELECT 1 FROM lines d WHERE d.is_mapped AND d.used_for = 'Ingredient')
              THEN 'made here' END
  FROM lines l
$function$
;

