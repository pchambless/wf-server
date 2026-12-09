CREATE OR REPLACE FUNCTION whatsfresh.api_product_types()
 RETURNS TABLE(id integer, account_id integer, account text, name text, fsma_class_id integer, fsma_class text, fsma_class_description text)
 LANGUAGE sql
 STABLE
AS $function$
  -- The caller's account and selected line from the context store; body in tf_product_types (task 975).
  -- Kept for callers not yet passing both themselves; old order kept.
  -- Columns listed (task 988): the stateless body returns more columns than this wrapper does.
  SELECT id, account_id, account, name, fsma_class_id, fsma_class, fsma_class_description
  FROM whatsfresh.tf_product_types(whatsfresh.c_getval('account_id')::integer,
                                   whatsfresh.c_getval('product_type_id')::integer)
  ORDER BY id
$function$
;

