CREATE OR REPLACE FUNCTION whatsfresh.tf_product_batches(p_account_id integer, p_product_id integer)
 RETURNS TABLE(id integer, product_id integer, product_name text, event_date text, batch_number text, qty_measure text, location text, best_by_date date, comments text, location_id integer, measure_id integer, available boolean)
 LANGUAGE sql
 STABLE
AS $function$
  -- The batches of one product of one account (or the shared account 0); a product with none gives one
  -- 'No Batches' row (task 978, stateless Stage 2; body was api_product_batches). The product comes from
  -- entities directly: api_products() also filtered on the context product_type_id, which emptied the list when
  -- the selected product line did not match. No ORDER BY: callers order.
  --   FROM (SELECT pb.* FROM _ctx, whatsfresh.tf_product_batches((_ctx.c->>'account_id')::int,
  --         nullif(_ctx.c->>'product_id', '')::int) pb) b
  SELECT b.batch_id, a.id, a.name::text, b.batch_date::text, coalesce(b.batch_number, 'No Batches'),
         concat(b.batch_qty, ' ', whatsfresh.f_measure(b.measure_id)), whatsfresh.f_location(b.location_id),
         b.best_by_date, b.comments, b.location_id, b.measure_id, b.available
  FROM whatsfresh.entities a
  LEFT JOIN whatsfresh.vw_batches_fda b ON a.id = b.entity_id AND b.entity_kind = 'Prod'
  WHERE a.entity_kind = 'Prod'
    AND a.id = p_product_id
    AND a.account_id IN (p_account_id, 0)
$function$
;

