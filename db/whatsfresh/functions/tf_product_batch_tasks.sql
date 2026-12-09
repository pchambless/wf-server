CREATE OR REPLACE FUNCTION whatsfresh.tf_product_batch_tasks(p_account_id integer, p_product_batch_id integer)
 RETURNS TABLE(id integer, product_type_id integer, batch_id integer, batch_number text, task_id integer, task text, ordr integer, comments text, workers text, measure_value numeric)
 LANGUAGE sql
 STABLE
AS $function$
  -- The tasks of one product batch: each task of the batch's product line, with what was recorded for it on this
  -- batch (task 977, stateless Stage 2; body was api_product_batch_tasks). A deleted task still shows when it has
  -- a record. Only batches of p_account_id or the shared account 0 (api_product_batch_tasks had no account check).
  -- No ORDER BY: callers order their own rows (ordr, then task_id).
  --   FROM (SELECT bt.* FROM _ctx, whatsfresh.tf_product_batch_tasks((_ctx.c->>'account_id')::int,
  --         nullif(_ctx.c->>'product_batch_id', '')::int) bt) a
  SELECT pbt.id,
         t.product_type_id,
         b.id AS batch_id,
         b.batch_number,
         t.id AS task_id,
         t.name AS task,
         t.ordr,
         pbt.comments,
         pbt.workers,
         pbt.measure_value
  FROM whatsfresh.batches b
  JOIN whatsfresh.entities e ON e.id = b.entity_id AND e.entity_kind = b.entity_kind
  JOIN whatsfresh.tasks t ON t.product_type_id = e.entity_type_id
  LEFT JOIN whatsfresh.product_batch_tasks pbt
    ON pbt.task_id = t.id
   AND pbt.batch_id = b.id
   AND pbt.deleted_at IS NULL
  WHERE b.id = p_product_batch_id
    AND b.entity_kind = 'Prod'
    AND b.account_id IN (p_account_id, 0)
    AND (t.deleted_at IS NULL OR pbt.id IS NOT NULL)
$function$
;

