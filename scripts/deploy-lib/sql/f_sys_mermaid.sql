CREATE OR REPLACE FUNCTION deployment.f_sys_mermaid(p_parent_id integer)
 RETURNS text
 LANGUAGE sql
 STABLE
AS $function$
WITH RECURSIVE sub AS (
  SELECT id, id AS child FROM deployment.sys_node WHERE parent_id = p_parent_id AND deleted_at IS NULL
  UNION ALL
  SELECT n.id, s.child FROM deployment.sys_node n JOIN sub s ON n.parent_id = s.id WHERE n.deleted_at IS NULL
), rolled AS (
  SELECT a.child AS f, b.child AS t, e.kind, count(*) AS n
    FROM deployment.sys_edge e JOIN sub a ON a.id = e.from_node_id JOIN sub b ON b.id = e.to_node_id
   WHERE e.deleted_at IS NULL AND a.child <> b.child
   GROUP BY 1, 2, 3
)
SELECT 'flowchart LR' || E'\n' ||
  coalesce((SELECT string_agg(format('  n%s["%s<br/><small>%s</small>"]', id,
                    replace(name, '"', '#quot;'), kind), E'\n' ORDER BY kind, name)
              FROM deployment.sys_node WHERE parent_id = p_parent_id AND deleted_at IS NULL), '') || E'\n' ||
  coalesce((SELECT string_agg(format('  n%s -->|%s%s| n%s', f, kind,
                    CASE WHEN n > 1 THEN ' ' || n ELSE '' END, t), E'\n' ORDER BY f, t, kind)
              FROM rolled), '')
$function$
;

