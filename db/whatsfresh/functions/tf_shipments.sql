CREATE OR REPLACE FUNCTION whatsfresh.tf_shipments(p_account_id integer, p_include_deleted boolean DEFAULT false)
 RETURNS TABLE(id integer, account_id integer, batch_id integer, location_id integer, customer text, ship_date date, quantity numeric, measure text, qty_measure text, reference text, comments text, deleted_at timestamp without time zone)
 LANGUAGE sql
 STABLE
AS $function$
  -- Task 1051: shipments of one account, with the customer name and measure, for templates.
  -- Templates pass the account from _ctx as a join column:
  --   FROM (SELECT s.* FROM _ctx, whatsfresh.tf_shipments((_ctx.c->>'account_id')::int) s) sh
  -- Task 1045: p_include_deleted = true for the recall shipments grid (restore toggle); returns deleted_at.
  SELECT s.id,
         s.account_id,
         s.batch_id,
         s.location_id,
         v.name::text,
         s.ship_date,
         s.quantity,
         m.name::text,
         concat_ws(' ', trim_scale(s.quantity)::text, m.name),
         s.reference::text,
         s.comments,
         s.deleted_at
    FROM whatsfresh.shipments s
    LEFT JOIN whatsfresh.vw_locations v ON v.id = s.location_id
    LEFT JOIN whatsfresh.measures m ON m.id = s.measure_id
   WHERE s.account_id = p_account_id
     AND (p_include_deleted OR s.deleted_at IS NULL)
$function$
;

