CREATE OR REPLACE FUNCTION whatsfresh.tf_batch_mapping(p_account_id integer, p_ingredient_id integer, p_target_batch_id integer)
 RETURNS TABLE(map_id integer, batch_id integer, batch_number text, batch_date date, brand text, mapped boolean, available boolean)
 LANGUAGE sql
 STABLE
AS $function$
  -- Batches of the selected recipe line (p_ingredient_id) with whether each is mapped to the target batch. Task 1049:
  -- any kind, so a product made in-house (a brine) lists its product batches. Task 1045: values as parameters.
  SELECT lm.id, b.id, b.batch_number::text, b.event_date, whatsfresh.f_brand(b.brand_id), (lm.id IS NOT NULL), b.available
  FROM whatsfresh.batches b
  LEFT JOIN LATERAL (
    SELECT l.id FROM whatsfresh.lineage l
    WHERE l.source_batch_id = b.id AND l.target_batch_id = p_target_batch_id
    LIMIT 1) lm ON true
  WHERE b.entity_id = p_ingredient_id
    AND b.account_id = p_account_id
$function$
;

