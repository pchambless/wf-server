CREATE OR REPLACE FUNCTION whatsfresh.tf_product_types(p_account_id integer, p_product_type_id integer)
 RETURNS TABLE(id integer, account_id integer, account text, name text, fsma_class_id integer, fsma_class text, fsma_class_description text)
 LANGUAGE sql
 STABLE
AS $function$
  -- Product lines of one account plus the shared account 0 (task 975, stateless Stage 2; body was api_product_types).
  -- p_product_type_id = the selected line, kept even when soft-deleted. dd_preserve_id is set per call by
  -- studio.api_select_form for the dropdown's current value. No ORDER BY: callers order their own rows.
  --   FROM (SELECT pt.* FROM _ctx, whatsfresh.tf_product_types((_ctx.c->>'account_id')::int, nullif(_ctx.c->>'product_type_id', '')::int) pt) a
  SELECT et.id, et.account_id,
         whatsfresh.f_account(et.account_id) as account,
         et.name,
         et.fsma_class_id,
         fc.name as fsma_class,
         fc.description as fsma_class_description
  FROM whatsfresh.entity_types et
  LEFT JOIN studio.fsma_classifications fc ON fc.id = et.fsma_class_id
  WHERE et.entity_kind = 'Prod'
    AND (et.deleted_at IS NULL
         OR et.id = p_product_type_id
         OR et.id::text = current_setting('whatsfresh.dd_preserve_id', true))
    AND et.account_id IN (p_account_id, 0)
$function$
;
