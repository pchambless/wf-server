CREATE OR REPLACE FUNCTION whatsfresh.tf_brands(p_account_id integer, p_brand_id integer, p_include_deleted boolean DEFAULT false)
 RETURNS TABLE(id integer, account_id integer, account text, batch_cnt integer, name text, url text, comments text, deleted_at timestamp without time zone)
 LANGUAGE sql
 STABLE
AS $function$
  -- Brands of one account plus the shared account 0 (task 984, stateless Stage 2, guidance 47; body was api_brands).
  -- p_brand_id = the selected brand, kept when soft-deleted. p_include_deleted = true for the maintenance grid.
  -- batch_cnt counts only this account's purchase lots of the brand (it used to count every account's). No ORDER BY.
  SELECT a.id, a.account_id, whatsfresh.f_account(a.account_id) AS account,
         coalesce(b.batch_cnt, 0)::int,
         a.name, a.url, a.comments, a.deleted_at
  FROM whatsfresh.brands a
  LEFT JOIN (
    SELECT x.brand_id, count(*) AS batch_cnt
    FROM whatsfresh.batches x
    WHERE x.entity_kind = 'Shop' AND x.account_id = p_account_id
    GROUP BY x.brand_id
  ) b ON b.brand_id = a.id
  WHERE (p_include_deleted
         OR a.deleted_at IS NULL
         OR a.id = p_brand_id
         OR a.id::text = current_setting('whatsfresh.dd_preserve_id', true))
    AND a.account_id IN (p_account_id, 0)
$function$
;

