CREATE OR REPLACE FUNCTION whatsfresh.tf_products(p_account_id integer, p_product_id integer, p_product_type_id integer)
 RETURNS TABLE(id integer, account_id integer, account text, name text, code text, product_type_id integer, product_type text, description text, recipe_quantity integer, qty_meas text, default_measure_id integer, default_measure text, best_by_days integer, default_location_id integer, default_location text, upc_item_reference text, upc_check_digit text)
 LANGUAGE sql
 STABLE
AS $function$
  -- Products of one account plus the shared account 0 (task 978, stateless Stage 2; body was api_products).
  -- p_product_id = the selected product, kept when soft-deleted; p_product_type_id = the selected product line,
  -- NULL for all lines. dd_preserve_id is set per call by studio.api_select_form. No ORDER BY: callers order.
  --   FROM (SELECT p.* FROM _ctx, whatsfresh.tf_products((_ctx.c->>'account_id')::int,
  --         nullif(_ctx.c->>'product_id', '')::int, nullif(_ctx.c->>'product_type_id', '')::int) p) a
  SELECT id, account_id,
         whatsfresh.f_account(account_id) as account,
         name, code, entity_type_id AS product_type_id,
         whatsfresh.f_product_type(id) as product_type,
         description, recipe_quantity,
         concat(recipe_quantity,' ',whatsfresh.f_measure(default_measure_id)::text)::text,
         default_measure_id, whatsfresh.f_measure(default_measure_id)::text,
         best_by_days,
         default_location_id, whatsfresh.f_location(default_location_id)::text,
         upc_item_reference, upc_check_digit
  FROM whatsfresh.entities
  WHERE entity_kind = 'Prod'
    AND (deleted_at IS NULL
         OR id = p_product_id
         OR id::text = current_setting('whatsfresh.dd_preserve_id', true))
    AND account_id IN (p_account_id, 0)
    AND (p_product_type_id IS NULL OR entity_type_id = p_product_type_id)
$function$
;
