CREATE OR REPLACE FUNCTION whatsfresh.tf_product_types(p_account_id integer, p_product_type_id integer, p_include_deleted boolean DEFAULT false)
 RETURNS TABLE(id integer, account_id integer, account text, name text, fsma_class_id integer, fsma_class text, fsma_class_description text, deleted_at timestamp without time zone, is_ingredient boolean)
 LANGUAGE sql
 STABLE
AS $function$
  -- Product lines of one account plus the shared account 0 (task 975, stateless Stage 2; body was api_product_types).
  -- p_product_type_id = the selected line, kept even when soft-deleted. dd_preserve_id is set per call by
  -- the dropdown builder for the dropdown's current value. No ORDER BY: callers order their own rows.
  -- Task 988 (guidance 47): returns deleted_at; p_include_deleted = true for the maintenance grid (restore toggle).
  -- Task 1047: returns is_ingredient (products of this line can be used as ingredients in other recipes).
  SELECT et.id, et.account_id,
         whatsfresh.f_account(et.account_id) as account,
         et.name,
         et.fsma_class_id,
         fc.name as fsma_class,
         fc.description as fsma_class_description,
         et.deleted_at,
         et.is_ingredient
  FROM whatsfresh.entity_types et
  LEFT JOIN studio.fsma_classifications fc ON fc.id = et.fsma_class_id
  WHERE et.entity_kind = 'Prod'
    AND (p_include_deleted
         OR et.deleted_at IS NULL
         OR et.id = p_product_type_id
         OR et.id::text = current_setting('whatsfresh.dd_preserve_id', true))
    AND et.account_id IN (p_account_id, 0)
$function$
;

