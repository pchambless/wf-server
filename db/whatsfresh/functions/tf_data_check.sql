CREATE OR REPLACE FUNCTION whatsfresh.tf_data_check(p_account_id integer)
 RETURNS TABLE(grp text, grp_label text, check_code text, check_label text, check_ordr integer, record_kind text, record_id integer, record_label text, entity_type_id integer, product_id integer, detail text)
 LANGUAGE sql
 STABLE
AS $function$
  -- Task 1036: the Data Check report and button: every check except those kept for Helpful Hints only (in_data_check false).
  SELECT d.grp, d.grp_label, d.check_code, d.check_label, d.check_ordr, d.record_kind, d.record_id, d.record_label,
         d.entity_type_id, d.product_id, d.detail
    FROM whatsfresh.tf_data_check_all(p_account_id) d
    JOIN studio.data_checks c ON c.code = d.check_code AND c.in_data_check
$function$
;

