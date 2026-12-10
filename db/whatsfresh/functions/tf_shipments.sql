CREATE OR REPLACE FUNCTION whatsfresh.tf_shipments(p_account_id integer)
 RETURNS TABLE(id integer, account_id integer, batch_id integer, location_id integer, customer text, ship_date date, quantity numeric, measure text, qty_measure text, reference text, comments text)
 LANGUAGE sql
 STABLE
AS $function$
  -- Task 1051: live shipments of one account, with the customer name and measure, for templates.
  -- Templates pass the account from _ctx as a join column:
  --   FROM (SELECT s.* FROM _ctx, whatsfresh.tf_shipments((_ctx.c->>'account_id')::int) s) sh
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
         s.comments
    FROM whatsfresh.shipments s
    LEFT JOIN whatsfresh.vw_locations v ON v.id = s.location_id
    LEFT JOIN whatsfresh.measures m ON m.id = s.measure_id
   WHERE s.account_id = p_account_id
     AND s.deleted_at IS NULL
$function$
;
