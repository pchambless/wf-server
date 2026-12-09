CREATE OR REPLACE FUNCTION whatsfresh.tf_tasks(p_account_id integer, p_task_id integer, p_product_type_id integer, p_include_deleted boolean DEFAULT false)
 RETURNS TABLE(id integer, account_id integer, account text, name text, ordr integer, product_type_id integer, product_type text, description text, deleted_at timestamp without time zone)
 LANGUAGE sql
 STABLE
AS $function$
  -- Batch tasks of one account plus the shared account 0 (task 984, stateless Stage 2, guidance 47; body was api_tasks).
  -- p_task_id = the selected task, kept when soft-deleted. p_product_type_id = the product line; NULL = every line
  -- (a form looking up one task by id passes NULL). p_include_deleted = true for the maintenance grid. No ORDER BY.
  SELECT id, account_id, whatsfresh.f_account(account_id) AS account,
         name, ordr, product_type_id,
         whatsfresh.f_product_type(product_type_id) AS product_type,
         description, deleted_at
  FROM whatsfresh.tasks
  WHERE (p_include_deleted
         OR deleted_at IS NULL
         OR id = p_task_id
         OR id::text = current_setting('whatsfresh.dd_preserve_id', true))
    AND account_id IN (p_account_id, 0)
    AND (p_product_type_id IS NULL OR product_type_id = p_product_type_id)
$function$
;

