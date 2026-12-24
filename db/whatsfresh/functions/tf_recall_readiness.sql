CREATE OR REPLACE FUNCTION whatsfresh.tf_recall_readiness(p_account_id integer)
 RETURNS TABLE(pct integer, records integer, records_ready integer, batches integer, batches_ready integer, recent_batches integer, recent_ready integer)
 LANGUAGE sql
 STABLE
AS $function$
  -- Task 1117: how much of what a recall needs is filled in, for one account. One row always.
  -- records = the batches, suppliers and customers the recall checks look at (same windows as tf_data_check_all: change both together).
  -- A record with any recall gap is not ready, and counts once however many gaps it has. The gaps come from tf_data_check_all,
  -- so what counts as a gap is decided there and in data_checks (grp = recall).
  -- pct rounds down, so 100 means nothing is left to fix; NULL for an account with no batch in the window.
  -- recent_* = batches dated in the last 2 months. Only what was entered is measured: an unrecorded shipment is not seen.
WITH gap AS MATERIALIZED (
  SELECT DISTINCT d.record_kind, d.record_id FROM whatsfresh.tf_data_check_all(p_account_id) d WHERE d.grp = 'recall'
), win AS MATERIALIZED (
  SELECT b.id, b.event_date
    FROM whatsfresh.batches b
    JOIN whatsfresh.entities e ON e.id = b.entity_id AND e.account_id = p_account_id AND e.deleted_at IS NULL
   WHERE b.account_id = p_account_id AND b.entity_kind = 'Prod' AND b.deleted_at IS NULL
     AND (b.event_date >= current_date - 365
          OR coalesce(b.best_by_date, b.event_date + e.best_by_days) >= current_date)
), rec AS (
  SELECT 'batch'::text AS kind, w.id, w.event_date >= current_date - interval '2 months' AS recent FROM win w
  UNION ALL
  SELECT 'location', l.id, false
    FROM whatsfresh.locations l
   WHERE l.account_id = p_account_id AND l.deleted_at IS NULL
     AND ((l.is_supplier
           AND (EXISTS (SELECT 1 FROM whatsfresh.batches b
                         WHERE b.location_id = l.id AND b.entity_kind = 'Shop' AND b.deleted_at IS NULL
                           AND b.event_date >= current_date - 365)
                OR EXISTS (SELECT 1 FROM whatsfresh.shop_events s
                            WHERE s.location_id = l.id AND s.deleted_at IS NULL AND s.event_date >= current_date - 365)))
          OR (l.is_customer
              AND EXISTS (SELECT 1 FROM whatsfresh.shipments s JOIN win w ON w.id = s.batch_id
                           WHERE s.location_id = l.id AND s.deleted_at IS NULL)))
), n AS (
  SELECT count(*)::int AS records,
         count(*) FILTER (WHERE g.record_id IS NULL)::int AS records_ready,
         count(*) FILTER (WHERE r.kind = 'batch')::int AS batches,
         count(*) FILTER (WHERE r.kind = 'batch' AND g.record_id IS NULL)::int AS batches_ready,
         count(*) FILTER (WHERE r.recent)::int AS recent_batches,
         count(*) FILTER (WHERE r.recent AND g.record_id IS NULL)::int AS recent_ready
    FROM rec r LEFT JOIN gap g ON g.record_kind = r.kind AND g.record_id = r.id
)
SELECT CASE WHEN n.batches > 0 THEN floor(100.0 * n.records_ready / n.records)::int END,
       n.records, n.records_ready, n.batches, n.batches_ready, n.recent_batches, n.recent_ready
  FROM n
$function$
;

