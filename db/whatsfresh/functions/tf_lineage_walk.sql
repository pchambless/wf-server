CREATE OR REPLACE FUNCTION whatsfresh.tf_lineage_walk(p_account_id integer, p_batch_id integer, p_down boolean DEFAULT true)
 RETURNS TABLE(id integer, account_id integer, event_type text, srce_batch_id integer, srce_entity_type_id integer, srce_entity_id integer, srce_entity_name text, srce_batch_number text, srce_qty_measure text, srce_lot_code text, srce_date text, srce_location text, trgt_batch_id integer, trgt_entity_type_id integer, trgt_entity_id integer, trgt_entity_name text, trgt_batch_number text, trgt_batch_qty numeric, trgt_qty_measure text, trgt_lot_code text, trgt_date text, trgt_location text, recipe_theory_qty numeric, recipe_meas text, depth integer, via text, path integer[])
 LANGUAGE sql
 STABLE
AS $function$
  -- Task 1050: every lineage row reachable from one batch, any number of steps, for trace and recall.
  -- p_down = true: where the batch went (a vinegar lot, then the brine made with it, then the pickles made
  -- with that brine). p_down = false: where it came from. depth 1 = direct. via names the prepared batches
  -- in between, oldest step first ('Float Trip Brine FTP0001'); empty for direct rows. A batch already on the
  -- path is never visited again, and the walk stops at 10 steps. Rows come from tf_lineage (account scope).
  -- path lists the batch ids from the start batch to this row's batch (task 1051 sorts the tree report by it).
  WITH RECURSIVE w (lineage_id, next_batch, depth, path, via) AS (
    SELECT l.id,
           CASE WHEN p_down THEN l.target_batch_id ELSE l.source_batch_id END,
           1,
           ARRAY[p_batch_id, CASE WHEN p_down THEN l.target_batch_id ELSE l.source_batch_id END],
           ''::text
      FROM whatsfresh.lineage l
     WHERE l.account_id IN (p_account_id, 0)
       AND p_batch_id = CASE WHEN p_down THEN l.source_batch_id ELSE l.target_batch_id END
    UNION ALL
    SELECT l.id,
           CASE WHEN p_down THEN l.target_batch_id ELSE l.source_batch_id END,
           w.depth + 1,
           w.path || CASE WHEN p_down THEN l.target_batch_id ELSE l.source_batch_id END,
           concat_ws(' > ', nullif(w.via, ''), (SELECT concat(e.name, ' ', b.batch_number)
                                                   FROM whatsfresh.batches b
                                                   JOIN whatsfresh.entities e ON e.id = b.entity_id
                                                  WHERE b.id = w.next_batch))
      FROM w
      JOIN whatsfresh.lineage l
        ON w.next_batch = CASE WHEN p_down THEN l.source_batch_id ELSE l.target_batch_id END
     WHERE l.account_id IN (p_account_id, 0)
       AND w.depth < 10
       AND NOT (CASE WHEN p_down THEN l.target_batch_id ELSE l.source_batch_id END = ANY (w.path))
  )
  SELECT t.id, t.account_id, t.event_type,
         t.srce_batch_id, t.srce_entity_type_id, t.srce_entity_id, t.srce_entity_name, t.srce_batch_number,
         t.srce_qty_measure, t.srce_lot_code, t.srce_date, t.srce_location,
         t.trgt_batch_id, t.trgt_entity_type_id, t.trgt_entity_id, t.trgt_entity_name, t.trgt_batch_number,
         t.trgt_batch_qty, t.trgt_qty_measure, t.trgt_lot_code, t.trgt_date, t.trgt_location,
         t.recipe_theory_qty, t.recipe_meas, w.depth, w.via, w.path
    FROM w
    JOIN whatsfresh.tf_lineage(p_account_id) t ON t.id = w.lineage_id
$function$
;

