CREATE OR REPLACE FUNCTION whatsfresh.tf_lineage(p_account_id integer)
 RETURNS TABLE(id integer, account_id integer, account text, event_type text, batch_ratio numeric, srce_batch_id integer, srce_entity_type_id integer, srce_entity_id integer, srce_entity_name text, srce_batch_number text, srce_batch_qty numeric, srce_recipe_qty numeric, recipe_meas text, recipe_theory_qty numeric, srce_lot_code text, srce_qty_measure text, srce_date text, srce_location text, srce_batch_key text, srce_brand text, trgt_batch_id integer, trgt_entity_type_id integer, trgt_entity_id integer, trgt_entity_name text, trgt_batch_number text, trgt_batch_qty numeric, trgt_lot_code text, trgt_qty_measure text, trgt_date text, trgt_location text, trgt_batch_key text, trgt_brand text, comments text)
 LANGUAGE sql
 STABLE
AS $function$
  -- Lineage rows (Shop lot -> Prod batch) for one account plus account 0 (task 959, stateless Stage 2: tf_ takes
  -- everything as parameters). Templates pass the account from _ctx as a join column, never a scalar subquery:
  --   FROM (SELECT al.* FROM _ctx, whatsfresh.tf_lineage((_ctx.c->>'account_id')::int) al) l

  SELECT l.id,
		l.account_id,
		whatsfresh.f_account(l.account_id),
		l.event_type,
		trgt.batch_ratio::numeric,
         l.source_batch_id,
        src.entity_type_id,
		src.entity_id,
         concat(src.entity_type, '.', src.entity_name),
		src.batch_number,
        src.batch_qty::numeric,
		pr.quantity::numeric as srce_recipe_qty,
		whatsfresh.f_measure(pr.measure_id),
        (pr.quantity::numeric * trgt.batch_ratio::numeric)::numeric as recipe_theory_qty,
		src.fsma_lot_code,
        src.qty_measure::text,
		src.event_date::text,
		src.location::text,
		src.batch_event_key::text,
		src.brand::text,
         l.target_batch_id::integer,
        trgt.entity_type_id,
		trgt.entity_id,
         concat(trgt.entity_type, '.',trgt.entity_name)::text,
		trgt.batch_number,
        trgt.batch_qty::numeric,
		trgt.fsma_lot_code,
         trgt.qty_measure::text,
		trgt.event_date::text,
		trgt.location,
		trgt.batch_event_key::text,
		trgt.brand::text,
         l.comments
  FROM whatsfresh.lineage l
  JOIN (SELECT * FROM whatsfresh.tf_batches(p_account_id)) src
     ON l.source_batch_id = src.id
  JOIN (SELECT * FROM whatsfresh.tf_batches(p_account_id)) trgt
    ON l.target_batch_id = trgt.id
  -- The recipe only decorates a lineage row with the current quantity; it must never decide whether the row
  -- exists. A recipe row that was deactivated (ingredient swapped out) used to hide every lineage row for that
  -- (product, ingredient) pair, so trace reports lost historical ingredient lots (task 620). One active recipe
  -- row at most per lineage row, which also stops duplicate active recipe rows fanning the lineage out.
  LEFT JOIN LATERAL (
    SELECT r.quantity, r.measure_id
      FROM whatsfresh.product_recipes r
     WHERE r.product_id = trgt.entity_id
       AND r.ingredient_id = src.entity_id
       AND r.deleted_at IS NULL
     ORDER BY r.id
     LIMIT 1
  ) pr ON true
  WHERE l.account_id IN (p_account_id, 0)
  and src.entity_kind IN ('Shop', 'Prod')  -- task 1049: a product made in-house (brine batch) can be a source
  and trgt.entity_kind = 'Prod'
  ORDER BY l.id DESC;
$function$
;

