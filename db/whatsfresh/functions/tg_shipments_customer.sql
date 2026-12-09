CREATE OR REPLACE FUNCTION whatsfresh.tg_shipments_customer()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
BEGIN
  -- Task 1005: tick the customer role on the location a shipment goes to.
  UPDATE whatsfresh.locations SET is_customer = true
   WHERE id = NEW.location_id AND NOT is_customer;
  RETURN NULL;
END
$function$
;

