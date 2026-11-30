CREATE OR REPLACE FUNCTION whatsfresh.api_user_activity_tables(p_user_id integer, p_days integer DEFAULT 14)
 RETURNS TABLE(account_id integer, account text, tbl text, created bigint, edited bigint, deleted bigint, last_activity text)
 LANGUAGE plpgsql
 STABLE
AS $function$
-- Per account and table: what a user created, edited and deleted in the last p_days days, from the audit
-- columns on each row. The row stamp is the user's email (v2) or first name (legacy copies); a first name
-- only counts when no other live user shares it. Hard-deleted lineage rows are not visible here.
-- The table list is read from the catalog (task 964): every whatsfresh table with created_by except accounts,
-- users and context_store; a table without account_id takes it from the parent its single-column foreign key
-- points at. A new table is counted with no change here (shopping trips, shipments and recalls were missed
-- while the list was hand-kept).
DECLARE
  v_src text;
BEGIN
  SELECT x.src INTO v_src FROM (
  WITH t AS (
      SELECT c.oid, c.relname,
             EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attname = 'account_id' AND NOT a.attisdropped) AS has_acct,
             EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attname = 'updated_by' AND NOT a.attisdropped) AS has_upd,
             EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attname = 'deleted_by' AND NOT a.attisdropped) AS has_del
        FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
       WHERE n.nspname = 'whatsfresh' AND c.relkind = 'r'
         AND EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attname = 'created_by' AND NOT a.attisdropped)
         AND c.relname NOT IN ('accounts', 'users', 'context_store')   -- admin/session tables, not account work
    ),
    par AS (  -- for tables without account_id: the first single-column FK to a table that has one
      SELECT DISTINCT ON (t.oid) t.oid, pc.relname AS parent, ca.attname AS fk_col, pa.attname AS pk_col
        FROM t JOIN pg_constraint k ON k.conrelid = t.oid AND k.contype = 'f' AND array_length(k.conkey, 1) = 1
        JOIN pg_class pc ON pc.oid = k.confrelid
        JOIN pg_attribute ca ON ca.attrelid = t.oid AND ca.attnum = k.conkey[1]
        JOIN pg_attribute pa ON pa.attrelid = k.confrelid AND pa.attnum = k.confkey[1]
       WHERE NOT t.has_acct
         AND EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = k.confrelid AND a.attname = 'account_id')
       ORDER BY t.oid, k.conname)
    SELECT string_agg(format(
             'SELECT %s AS account_id, %L::text AS tbl, t.created_at, t.created_by, %s AS updated_at, %s AS updated_by, %s AS deleted_at, %s AS deleted_by FROM whatsfresh.%I t%s',
             CASE WHEN t.has_acct THEN 't.account_id' ELSE 'p.account_id' END, t.relname,
             CASE WHEN t.has_upd THEN 't.updated_at' ELSE 'NULL::timestamp' END, CASE WHEN t.has_upd THEN 't.updated_by' ELSE 'NULL::text' END,
             CASE WHEN t.has_del THEN 't.deleted_at' ELSE 'NULL::timestamp' END, CASE WHEN t.has_del THEN 't.deleted_by' ELSE 'NULL::text' END,
             t.relname,
             CASE WHEN t.has_acct THEN '' ELSE format(' JOIN whatsfresh.%I p ON p.%I = t.%I', par.parent, par.pk_col, par.fk_col) END),
           E'\n    UNION ALL ' ORDER BY t.relname)
      FROM t LEFT JOIN par ON par.oid = t.oid
     WHERE t.has_acct OR par.oid IS NOT NULL
  ) AS x(src);
  RETURN QUERY EXECUTE $q$
  WITH u AS (
    SELECT lower(us.email) AS email,
           CASE WHEN (SELECT count(*) FROM whatsfresh.users o
                       WHERE o.deleted_at IS NULL AND lower(o.first_name) = lower(us.first_name)) = 1
                THEN lower(us.first_name) END AS first_name
      FROM whatsfresh.users us WHERE us.id = $1
  ),
  src AS (
    $q$ || v_src || $q$
  ),
  ev AS (
    SELECT s.account_id, s.tbl, 'created' AS kind, s.created_at AS ts, s.created_by AS who FROM src s
    UNION ALL SELECT s.account_id, s.tbl, 'edited', s.updated_at, s.updated_by FROM src s
      WHERE s.updated_at > s.created_at + interval '2 seconds'
    UNION ALL SELECT s.account_id, s.tbl, 'deleted', s.deleted_at, s.deleted_by FROM src s
      WHERE s.deleted_at IS NOT NULL
  ),
  mine AS (
    SELECT ev.* FROM ev, u
     WHERE ev.ts >= now() - make_interval(days => GREATEST($2, 1))
       AND lower(ev.who) IN (u.email, u.first_name)
  )
  SELECT m.account_id,
         a.name::text,
         m.tbl,
         count(*) FILTER (WHERE m.kind = 'created'),
         count(*) FILTER (WHERE m.kind = 'edited'),
         count(*) FILTER (WHERE m.kind = 'deleted'),
         to_char((max(m.ts) AT TIME ZONE 'UTC') AT TIME ZONE 'America/Chicago', 'YYYY-MM-DD HH24:MI')
    FROM mine m
    LEFT JOIN whatsfresh.accounts a ON a.id = m.account_id
   GROUP BY m.account_id, a.name, m.tbl
   ORDER BY max(m.ts) DESC, m.tbl
  $q$ USING p_user_id, p_days;
END
$function$
;

