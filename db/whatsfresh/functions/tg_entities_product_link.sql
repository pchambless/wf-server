CREATE OR REPLACE FUNCTION whatsfresh.tg_entities_product_link()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
-- Task 1205: keeps the product link of a Co-Pack or Resell ingredient right, whoever writes it. Any other row has none.
-- Once a delivery is recorded the link stays, so past batches never point at another product.
DECLARE
  v_used  text;
  v_other text;
BEGIN
  IF current_setting('whatsfresh.copying_prod', true) = 'on' THEN RETURN NEW; END IF;  -- rows prod already accepted
  IF NEW.entity_kind = 'Shop' THEN
    SELECT t.used_for INTO v_used FROM whatsfresh.entity_types t WHERE t.id = NEW.entity_type_id;
  END IF;
  IF coalesce(v_used, '') NOT IN ('Co-Pack', 'Resell') THEN NEW.product_id := NULL; END IF;

  IF TG_OP = 'UPDATE' AND OLD.product_id IS NOT NULL AND NEW.product_id IS DISTINCT FROM OLD.product_id
     AND EXISTS (SELECT 1 FROM whatsfresh.batches b WHERE b.entity_id = NEW.id AND b.deleted_at IS NULL) THEN
    RAISE EXCEPTION '% already has deliveries, so it stays linked to %.', OLD.name, (SELECT e.name FROM whatsfresh.entities e WHERE e.id = OLD.product_id);
  END IF;
  IF NEW.product_id IS NULL OR NEW.deleted_at IS NOT NULL THEN RETURN NEW; END IF;

  IF NOT EXISTS (SELECT 1 FROM whatsfresh.entities p WHERE p.id = NEW.product_id AND p.entity_kind = 'Prod' AND p.account_id = NEW.account_id) THEN
    RAISE EXCEPTION 'Pick one of your products.';
  END IF;
  SELECT i.name INTO v_other FROM whatsfresh.entities i WHERE i.product_id = NEW.product_id AND i.deleted_at IS NULL AND i.id <> NEW.id LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION '% is already linked to %. A product has one Co-Pack or Resell ingredient; the supplier is picked on each delivery.',
      (SELECT p.name FROM whatsfresh.entities p WHERE p.id = NEW.product_id), v_other;
  END IF;
  RETURN NEW;
END
$function$
;

