CREATE OR REPLACE FUNCTION whatsfresh.tf_copack_delivery(p_account_id integer, p_batch_id integer)
 RETURNS TABLE(id integer, ingredient_id integer, ingredient text, type_name text, batch_number text, total numeric, measure_id integer, amount numeric, event_date date, best_by_date date, location_id integer, our_id integer, our_number text, product_id integer, product text, our_total numeric, our_measure_id integer, our_date date, our_best_by date, our_location_id integer, our_batches text, problem text, ship_count integer, ship_total numeric)
 LANGUAGE sql
 STABLE
AS $function$
  -- Task 1204: one received delivery with our batch made from it, for correcting it on the Co-Pack & Resell page.
  -- ship_count / ship_total: what Shipments holds for our batch (ship_total in our batch's measure). Invoices kept elsewhere are not seen.
  -- problem is set when one form cannot correct both: no batch of ours, several of them, or ours came from several deliveries.
  WITH s AS (
    SELECT b.*, i.name AS ingredient, t.name AS type_name
      FROM whatsfresh.batches b
      JOIN whatsfresh.entities i ON i.id = b.entity_id
      JOIN whatsfresh.entity_types t ON t.id = i.entity_type_id AND t.used_for IN ('Co-Pack', 'Resell')
     WHERE b.id = p_batch_id AND b.account_id = p_account_id AND b.entity_kind = 'Shop' AND b.deleted_at IS NULL
  ), ours AS (
    SELECT p.*, e.name AS product,
           (SELECT count(*) FROM whatsfresh.lineage x
              JOIN whatsfresh.batches xb ON xb.id = x.source_batch_id AND xb.deleted_at IS NULL
              JOIN whatsfresh.entities xe ON xe.id = xb.entity_id
              JOIN whatsfresh.entity_types xt ON xt.id = xe.entity_type_id AND xt.used_for IN ('Co-Pack', 'Resell')
             WHERE x.target_batch_id = p.id) AS deliveries
      FROM s JOIN whatsfresh.lineage l ON l.source_batch_id = s.id
      JOIN whatsfresh.batches p ON p.id = l.target_batch_id AND p.entity_kind = 'Prod' AND p.deleted_at IS NULL AND p.account_id = p_account_id
      JOIN whatsfresh.entities e ON e.id = p.entity_id
  ), n AS (
    SELECT count(*) AS batches, max(deliveries) AS deliveries, string_agg(ours.batch_number, ', ' ORDER BY ours.batch_number) AS list, min(ours.id) AS one FROM ours
  )
  SELECT s.id, s.entity_id, s.ingredient::text, s.type_name::text, s.batch_number::text,
         trim_scale(s.quantity * coalesce(nullif(s.unit_quantity, 0), 1)), s.measure_id, round(s.quantity * coalesce(s.unit_price, 0), 2),
         s.event_date::date, s.best_by_date::date, s.location_id,
         o.id, o.batch_number::text, o.entity_id, o.product::text, trim_scale(o.quantity), o.measure_id, o.event_date::date, o.best_by_date::date, o.location_id,
         n.list,
         CASE WHEN n.batches = 0 THEN 'It is not linked to one of our batches yet.'
              WHEN n.batches > 1 THEN 'It went into more than one of our batches (' || n.list || ').'
              WHEN n.deliveries > 1 THEN 'Our batch ' || n.list || ' was made from more than one delivery.' END,
         h.n, h.total
    FROM s CROSS JOIN n LEFT JOIN ours o ON o.id = n.one
    CROSS JOIN LATERAL (SELECT count(*)::int AS n, coalesce(sum(x.quantity) FILTER (WHERE x.measure_id IS NOT DISTINCT FROM o.measure_id), 0) AS total
                          FROM whatsfresh.shipments x WHERE x.batch_id = o.id AND x.deleted_at IS NULL) h
$function$
;

