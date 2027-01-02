CREATE OR REPLACE FUNCTION whatsfresh.tf_copack_types(p_account_id integer, p_type_id integer)
 RETURNS TABLE(id integer, name text, used_for text, is_picked boolean)
 LANGUAGE sql
 STABLE
AS $function$
  -- Task 1204: the Purchase Types the Co-Pack & Resell page offers. is_picked = the one chosen on the page, or the only
  -- one there is, so a maker with a single type never has to choose. At most one row is picked. No ORDER BY.
  WITH t AS (
    SELECT x.id, x.name, x.used_for FROM whatsfresh.tf_ingredient_types(p_account_id, NULL) x
     WHERE x.used_for IN ('Co-Pack', 'Resell') AND x.account_id = p_account_id AND x.deleted_at IS NULL
  )
  SELECT t.id, t.name, t.used_for, coalesce(t.id = p_type_id, false) OR (SELECT count(*) FROM t) = 1 FROM t
$function$
;

