CREATE OR REPLACE FUNCTION deployment.f_sys_impact(p_node integer, p_max integer DEFAULT 6, p_kinds text[] DEFAULT '{reads,writes,calls,depends_on,fires_on,routes_to}'::text[])
 RETURNS TABLE(depth integer, node_id integer, layer text, kind text, obj text)
 LANGUAGE sql
 STABLE
AS $function$
WITH RECURSIVE up AS (
  SELECT 0 AS depth, p_node AS id
  UNION
  SELECT u.depth + 1, e.from_node_id FROM up u JOIN deployment.vw_sys_edges e ON e.to_node_id = u.id
   WHERE u.depth < p_max AND e.kind = ANY (p_kinds)
)
SELECT min(u.depth), n.id, n.layer, n.kind,
       n.scope || CASE WHEN n.scope <> '' THEN '.' ELSE '' END || coalesce(n.attrs->>'proname' || '()', n.name)
  FROM up u JOIN deployment.sys_node n ON n.id = u.id
 WHERE u.id <> p_node
 GROUP BY n.id, n.layer, n.kind, n.scope, n.name, n.attrs
$function$
;

