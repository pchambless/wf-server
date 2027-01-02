CREATE OR REPLACE FUNCTION whatsfresh.tf_data_check_all(p_account_id integer)
 RETURNS TABLE(grp text, grp_label text, check_code text, check_label text, check_ordr integer, record_kind text, record_id integer, record_label text, entity_type_id integer, product_id integer, detail text)
 LANGUAGE sql
 STABLE
AS $function$
  -- Task 1036: every check, Helpful Hints counts included; tf_data_check keeps only the checks shown in Data Check.
  -- Task 1011: one row per gap for one account (its own rows only, not the shared account 0).
  -- Batch checks cover product batches from the last year, or whose best-by has not passed (the batch's own
  -- best-by date, else event date plus the product's best-by days). Products, ingredients, recipes: no window.
  -- A unit named '-' (Undetermined) counts as no unit. Vendor lot number is never checked, and best-by days
  -- are a product setting only. Products not batched in 2 years (and older than 30 days) are a nudge to deactivate, not an ingredient one (Paul 2026-12-05).
WITH win AS (
  SELECT b.id, b.account_id, b.entity_id, b.batch_number, b.event_date, b.quantity, b.measure_id
    FROM whatsfresh.batches b
    JOIN whatsfresh.entities e ON e.id = b.entity_id
   WHERE b.account_id = p_account_id AND b.entity_kind = 'Prod' AND b.deleted_at IS NULL
     AND (b.event_date >= current_date - 365
          OR coalesce(b.best_by_date, b.event_date + e.best_by_days) >= current_date)
), dash AS (
  SELECT m.id FROM whatsfresh.measures m WHERE m.name = '-'
), ent AS (
  SELECT e.*, et.name AS type_name
    FROM whatsfresh.entities e
    LEFT JOIN whatsfresh.entity_types et ON et.id = e.entity_type_id
   WHERE e.account_id = p_account_id AND e.deleted_at IS NULL
), gaps AS (
  -- Task 1111: the group (recall or time) is the grp column of data_checks, set there and nowhere else.
  -- Rcpe Qty and Measure share one unit: batch ratio = Batch Qty / Rcpe Qty only when both are set.
  SELECT 'product_rcpe_qty'::text check_code, 'product'::text record_kind,
         e.id record_id, e.name::text record_label, e.entity_type_id, e.id product_id,
         CASE WHEN coalesce(e.recipe_quantity, 0) = 0 AND (e.default_measure_id IS NULL OR e.default_measure_id IN (SELECT id FROM dash))
              THEN 'No Rcpe Qty or Measure' WHEN coalesce(e.recipe_quantity, 0) = 0 THEN 'No Rcpe Qty' ELSE 'No Measure' END::text detail
    FROM ent e WHERE e.entity_kind = 'Prod'
     AND (coalesce(e.recipe_quantity, 0) = 0 OR e.default_measure_id IS NULL OR e.default_measure_id IN (SELECT id FROM dash))
  UNION ALL
  SELECT 'recipe_line_qty', 'recipe', r.id, concat(e.name, ': ', i.name),
         e.entity_type_id, e.id,
         CASE WHEN coalesce(r.quantity, 0) = 0 AND (r.measure_id IS NULL OR r.measure_id IN (SELECT id FROM dash))
              THEN 'No Quantity or Measure' WHEN coalesce(r.quantity, 0) = 0 THEN 'No Quantity' ELSE 'No Measure' END
    FROM whatsfresh.product_recipes r
    JOIN ent e ON e.id = r.product_id
    JOIN whatsfresh.entities i ON i.id = r.ingredient_id
   WHERE r.deleted_at IS NULL AND i.deleted_at IS NULL  -- task 1111: a line whose ingredient is inactive is not a gap
     AND (coalesce(r.quantity, 0) = 0 OR r.measure_id IS NULL OR r.measure_id IN (SELECT id FROM dash))
  UNION ALL
  SELECT 'batch_yield', 'batch', w.id, concat(e.name, ' ', w.batch_number, ' (', w.event_date, ')'),
         e.entity_type_id, e.id,
         CASE WHEN coalesce(w.quantity, 0) = 0 AND (w.measure_id IS NULL OR w.measure_id IN (SELECT id FROM dash)) THEN 'No Batch Qty or Measure'
              WHEN coalesce(w.quantity, 0) = 0 THEN 'No Batch Qty' ELSE 'No Measure' END
    FROM win w JOIN ent e ON e.id = w.entity_id
   WHERE (coalesce(w.quantity, 0) = 0 OR w.measure_id IS NULL OR w.measure_id IN (SELECT id FROM dash))
     AND w.event_date < current_date  -- task 1017: a batch dated today or later may be a plan, Batch Qty comes after cooking
  UNION ALL
  SELECT 'batch_lots', 'batch', w.id, concat(e.name, ' ', w.batch_number, ' (', w.event_date, ')'),
         e.entity_type_id, e.id, 'Nothing mapped on Batch Mapping'
    FROM win w JOIN ent e ON e.id = w.entity_id
   WHERE NOT EXISTS (SELECT 1 FROM whatsfresh.lineage l WHERE l.target_batch_id = w.id)
  UNION ALL
  SELECT 'supplier_contact', 'location', l.id, l.name::text, NULL::int, NULL::int, 'No Phone or Email'
    FROM whatsfresh.locations l
   WHERE l.account_id = p_account_id AND l.deleted_at IS NULL AND l.is_supplier
     AND nullif(trim(l.contact_phone), '') IS NULL AND nullif(trim(l.contact_email), '') IS NULL
     AND (EXISTS (SELECT 1 FROM whatsfresh.batches b
                   WHERE b.location_id = l.id AND b.entity_kind = 'Shop' AND b.deleted_at IS NULL
                     AND b.event_date >= current_date - 365)
          OR EXISTS (SELECT 1 FROM whatsfresh.shop_events s
                      WHERE s.location_id = l.id AND s.deleted_at IS NULL AND s.event_date >= current_date - 365))
  UNION ALL
  SELECT 'customer_contact', 'location', l.id, l.name::text, NULL, NULL, 'No Phone or Email'
    FROM whatsfresh.locations l
   WHERE l.account_id = p_account_id AND l.deleted_at IS NULL AND l.is_customer
     AND nullif(trim(l.contact_phone), '') IS NULL AND nullif(trim(l.contact_email), '') IS NULL
     AND EXISTS (SELECT 1 FROM whatsfresh.shipments s JOIN win w ON w.id = s.batch_id
                  WHERE s.location_id = l.id AND s.deleted_at IS NULL)
  UNION ALL
  SELECT 'ingredient_unit', 'ingredient', e.id, e.name::text, e.entity_type_id, NULL, 'Shopping trips fill in the Measure'
    FROM ent e WHERE e.entity_kind = 'Shop' AND (e.default_measure_id IS NULL OR e.default_measure_id IN (SELECT id FROM dash))
  UNION ALL
  SELECT 'product_kitchen', 'product', e.id, e.name::text, e.entity_type_id, e.id, 'Product batches fill in the Kitchen'
    FROM ent e WHERE e.entity_kind = 'Prod' AND e.default_location_id IS NULL
  UNION ALL
  SELECT 'product_best_by', 'product', e.id, e.name::text, e.entity_type_id, e.id, 'Product batches work out the Best By Date'
    FROM ent e WHERE e.entity_kind = 'Prod' AND coalesce(e.best_by_days, 0) = 0
  UNION ALL
  SELECT 'product_no_batches', 'product', e.id, e.name::text, e.entity_type_id, e.id,
         'Still made? If not, untick Active in the Products list'
    FROM ent e
   WHERE e.entity_kind = 'Prod' AND e.created_at < now() - interval '30 days'
     AND NOT EXISTS (SELECT 1 FROM whatsfresh.batches b
                      WHERE b.entity_id = e.id AND b.deleted_at IS NULL AND b.event_date >= current_date - 730)
  -- Task 1022: ingredients no active product uses and not bought in 2 years: a nudge to deactivate. Only for accounts that
  -- keep recipes (an account with none would see every ingredient). Supplies bought often stay off the list.
  UNION ALL
  SELECT 'ingredient_not_used', 'ingredient', e.id, e.name::text, e.entity_type_id, NULL,
         'Still used? If not, untick Active in the Ingredients list'
    FROM ent e
   WHERE e.entity_kind = 'Shop' AND e.created_at < now() - interval '30 days'
     AND e.product_id IS NULL  -- task 1205: a Co-Pack or Resell ingredient is used by its product, not by a recipe
     AND EXISTS (SELECT 1 FROM whatsfresh.product_recipes r JOIN ent p ON p.id = r.product_id WHERE r.deleted_at IS NULL)
     AND NOT EXISTS (SELECT 1 FROM whatsfresh.product_recipes r JOIN ent p ON p.id = r.product_id
                      WHERE r.ingredient_id = e.id AND r.deleted_at IS NULL)
     AND NOT EXISTS (SELECT 1 FROM whatsfresh.batches b
                      WHERE b.entity_id = e.id AND b.deleted_at IS NULL AND b.event_date >= current_date - 730)
  -- Task 1035: brands on no purchase in 2 years (never-used included): a nudge to deactivate (Paul 2026-12-09, for TMG).
  UNION ALL
  SELECT 'brand_not_used', 'brand', br.id, br.name::text, NULL, NULL,
         'Still bought? If not, untick Active in the Brands list'
    FROM whatsfresh.brands br
   WHERE br.account_id = p_account_id AND br.deleted_at IS NULL AND br.created_at < now() - interval '30 days'
     AND NOT EXISTS (SELECT 1 FROM whatsfresh.batches b
                      WHERE b.brand_id = br.id AND b.deleted_at IS NULL AND b.event_date >= current_date - 730)
)
SELECT c.grp::text,
       CASE c.grp WHEN 'recall' THEN 'Recall Readiness' ELSE 'Optional improvements' END,
       g.check_code, c.label, c.ordr,
       g.record_kind, g.record_id, g.record_label, g.entity_type_id, g.product_id, g.detail
  FROM gaps g
  -- Task 1033: labels and order live in the data_checks table (form's own field names, Paul 2026-12-05).
  JOIN studio.data_checks c ON c.code = g.check_code AND c.deleted_at IS NULL
$function$
;

