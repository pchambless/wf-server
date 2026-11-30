CREATE OR REPLACE FUNCTION whatsfresh.api_batches()
 RETURNS TABLE(id integer, account_id integer, account text, entity_kind text, entity_id integer, entity_type_id integer, entity_type text, entity_name text, fsma_lot_code text, batch_number text, recipe_qty integer, batch_qty numeric, batch_ratio numeric, event_date date, measure_id integer, measure text, qty_measure text, location_id integer, location text, lot_number text, unit_quantity numeric, unit_price numeric, total numeric, brand_id integer, brand text, batch_event_key text, best_by_date date, comments text, available boolean, qty_price text)
 LANGUAGE sql
 STABLE
AS $function$
  -- The caller's account from the context store (task 956): kept for templates not yet passing it themselves.
  SELECT * FROM whatsfresh.api_batches(whatsfresh.c_getval('account_id')::integer)
$function$
;

CREATE OR REPLACE FUNCTION whatsfresh.api_batches(p_account_id integer)
 RETURNS TABLE(id integer, account_id integer, account text, entity_kind text, entity_id integer, entity_type_id integer, entity_type text, entity_name text, fsma_lot_code text, batch_number text, recipe_qty integer, batch_qty numeric, batch_ratio numeric, event_date date, measure_id integer, measure text, qty_measure text, location_id integer, location text, lot_number text, unit_quantity numeric, unit_price numeric, total numeric, brand_id integer, brand text, batch_event_key text, best_by_date date, comments text, available boolean, qty_price text)
 LANGUAGE sql
 STABLE
AS $function$
  -- Batches for one account plus the shared account 0 (task 956, stateless Stage 2). Templates pass the account
  -- from _ctx as a join column, never as a scalar subquery (that blocks inlining; ~400 ms instead of ~5):
  --   FROM (SELECT ab.* FROM _ctx, whatsfresh.api_batches((_ctx.c->>'account_id')::int) ab) b
 SELECT a.batch_id, a.account_id, whatsfresh.f_account(a.account_id)::text, a.entity_kind, a.entity_id, a.entity_type_id, a.entity_type, a.entity_name, a.fsma_lot_code, a.batch_number, a.recipe_qty::int, a.batch_qty::numeric, a.batch_ratio::numeric, a.batch_date::date, a.measure_id, a.measure, concat(a.batch_qty,' ',a.measure), a.location_id, a.location, a.lot_number, a.unit_quantity, a.unit_price, a.total::numeric, a.brand_id, a.brand, a.batch_event_key, a.best_by_date, a.comments, a.available, CASE WHEN a.unit_price > 0 THEN concat(trim_scale(a.batch_qty::numeric), ' @ ', chr(36), CASE WHEN a.unit_price = round(a.unit_price, 2) THEN to_char(a.unit_price, 'FM999990.00') ELSE trim_scale(a.unit_price)::text END, ' per ', trim_scale(coalesce(a.unit_quantity, 1)), ' ', coalesce(a.measure, '')) ELSE concat(a.batch_qty, ' ', a.measure) END FROM whatsfresh.vw_batches_fda a WHERE account_id IN (p_account_id, 0) ORDER BY a.batch_date DESC
$function$
;

