CREATE OR REPLACE FUNCTION whatsfresh.tf_price_compare(p_account_id integer, p_ingredient_id integer, p_type_id integer)
 RETURNS TABLE(n bigint, ingredient_id integer, ingredient text, measure text, supplier text, size numeric, row_recent boolean, lots bigint, latest_date date, latest text, freight text, low text, avg text, high text, spent text, measure_lots bigint, measure_recent bigint, first_of_measure boolean, first_old boolean, price_line text)
 LANGUAGE sql
 STABLE
AS $function$
  -- Purchase prices by ingredient, measure, supplier and purchase size, for one ingredient or one purchase type (pass the
  -- other as null). Feeds the Price Compare and Ingredient Prices reports. Order by n.
  -- Rows bought in the last 12 months (row_recent) come first within a measure, cheapest latest price on top, and count only
  -- those 12 months. The others follow, newest first, and count every lot.
  -- Prices are per one unit of the measure; from 10 cents up they show whole cents, below that up to 4 decimals.
  -- Freight entered on the shopping trip is split across the trip's priced lots by cost, so every price on the trip goes up by
  -- the same share (freight / spent). All prices and spent include it; freight is the part in latest.
  -- price_line is what a click sends to the Ingredient Batches grids: ingredient, measure, size, supplier, y (12 months) or a (all).
  WITH b AS (
    SELECT x.entity_id, x.entity_name, coalesce(x.measure, '(none)') AS measure, coalesce(x.location, '(no supplier)') AS supplier,
           trim_scale(coalesce(nullif(x.unit_quantity, 0), 1)) AS size, x.id, x.event_date, x.total * (1 + fr.share) AS total,
           x.event_date >= current_date - interval '12 months' AS is_recent,
           CASE WHEN x.unit_price > 0 THEN x.unit_price / coalesce(nullif(x.unit_quantity, 0), 1) * (1 + fr.share) END AS ppu,
           CASE WHEN x.unit_price > 0 THEN x.unit_price / coalesce(nullif(x.unit_quantity, 0), 1) * fr.share END AS fpu
    FROM   whatsfresh.tf_batches(p_account_id) x
    CROSS  JOIN LATERAL (
      SELECT coalesce((SELECT e.freight / nullif((SELECT sum(t.quantity * t.unit_price) FROM whatsfresh.batches t
                                  WHERE t.shop_event_id = e.id AND t.entity_kind = 'Shop' AND t.deleted_at IS NULL AND t.unit_price > 0), 0)
                       FROM   whatsfresh.batches me JOIN whatsfresh.shop_events e ON e.id = me.shop_event_id AND e.deleted_at IS NULL
                       WHERE  me.id = x.id AND e.freight > 0), 0) AS share) fr
    WHERE  x.entity_kind = 'Shop'
    AND    (x.entity_id = p_ingredient_id OR (p_ingredient_id IS NULL AND x.entity_type_id = p_type_id))
  ), k AS (
    SELECT b.*, bool_or(is_recent) OVER (PARTITION BY entity_id, measure, supplier, size) AS row_recent,
           count(*) OVER (PARTITION BY entity_id, measure) AS measure_lots,
           count(*) FILTER (WHERE is_recent) OVER (PARTITION BY entity_id, measure) AS measure_recent
    FROM   b
  ), g AS (
    SELECT entity_id, entity_name, measure, supplier, size, row_recent, measure_lots, measure_recent, count(*) AS lots,
           min(ppu) AS lo, avg(ppu) AS av, max(ppu) AS hi,
           (array_agg(ppu ORDER BY event_date DESC, id DESC) FILTER (WHERE ppu IS NOT NULL))[1] AS latest,
           (array_agg(fpu ORDER BY event_date DESC, id DESC) FILTER (WHERE ppu IS NOT NULL))[1] AS freight,
           max(event_date) FILTER (WHERE ppu IS NOT NULL) AS latest_date, max(event_date) AS last_bought,
           sum(total) FILTER (WHERE ppu IS NOT NULL) AS spent
    FROM   k
    WHERE  is_recent OR NOT row_recent
    GROUP  BY entity_id, entity_name, measure, supplier, size, row_recent, measure_lots, measure_recent
  ), o AS (
    SELECT g.*,
           row_number() OVER (ORDER BY entity_name, entity_id, measure_recent DESC, measure_lots DESC, measure, row_recent DESC,
                              CASE WHEN row_recent THEN latest END NULLS LAST, last_bought DESC, supplier, size) AS n
    FROM   g
  )
  SELECT o.n, o.entity_id, o.entity_name, o.measure, o.supplier, o.size, o.row_recent, o.lots, o.latest_date,
         p.latest, p.freight, p.low, p.avg, p.high,
         CASE WHEN o.spent IS NULL THEN '' ELSE chr(36) || to_char(round(o.spent), 'FM999,999,990') END,
         o.measure_lots, o.measure_recent,
         o.n = min(o.n) OVER (PARTITION BY o.entity_id, o.measure),
         NOT o.row_recent AND o.n = min(o.n) OVER (PARTITION BY o.entity_id, o.measure, o.row_recent),
         o.entity_id || ':' || left(md5(o.measure), 8) || ':' || o.size || ':' || left(md5(o.supplier), 8) || ':' || CASE WHEN o.row_recent THEN 'y' ELSE 'a' END
  FROM   o
  CROSS  JOIN LATERAL (
    SELECT max(t) FILTER (WHERE f.k = 'latest') AS latest, max(t) FILTER (WHERE f.k = 'freight') AS freight, max(t) FILTER (WHERE f.k = 'lo') AS low,
           max(t) FILTER (WHERE f.k = 'av') AS avg, max(t) FILTER (WHERE f.k = 'hi') AS high
    FROM  (SELECT v.k, CASE WHEN v.x IS NULL THEN '' WHEN v.x >= 0.10 THEN chr(36) || to_char(round(v.x, 2), 'FM999,990.00')
                            ELSE chr(36) || trim_scale(round(v.x, 4))::text END AS t
           FROM (VALUES ('latest', o.latest), ('freight', nullif(o.freight, 0)), ('lo', o.lo), ('av', o.av), ('hi', o.hi)) v(k, x)) f) p
$function$
;
