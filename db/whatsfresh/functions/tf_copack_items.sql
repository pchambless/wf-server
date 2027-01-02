CREATE OR REPLACE FUNCTION whatsfresh.tf_copack_items(p_account_id integer)
 RETURNS TABLE(ingredient_id integer, ingredient text, type_id integer, type_name text, used_for text, product_id integer, default_location_id integer)
 LANGUAGE sql
 STABLE
AS $function$
  -- Task 1205: the active Co-Pack and Resell ingredients of one account that are linked to a product, one per product.
  -- The link lives on the ingredient; recipes play no part in it. No ORDER BY.
  SELECT i.id, i.name::text, t.id, t.name::text, t.used_for::text, i.product_id, i.default_location_id
    FROM whatsfresh.entities i
    JOIN whatsfresh.entity_types t ON t.id = i.entity_type_id AND t.used_for IN ('Co-Pack', 'Resell')
   WHERE i.account_id = p_account_id AND i.entity_kind = 'Shop' AND i.deleted_at IS NULL AND i.product_id IS NOT NULL
$function$
;

