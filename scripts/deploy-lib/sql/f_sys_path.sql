CREATE OR REPLACE FUNCTION deployment.f_sys_path(p_from integer, p_to integer, p_max integer DEFAULT 8, p_kinds text[] DEFAULT '{reads,writes,calls,depends_on,fires_on,routes_to}'::text[])
 RETURNS TABLE(hops integer, path integer[])
 LANGUAGE sql
 STABLE
AS $function$
WITH RECURSIVE w AS (
  SELECT 0 AS hops, ARRAY[p_from] AS path
  UNION ALL
  SELECT w.hops + 1, w.path || e.to_node_id
    FROM w JOIN deployment.vw_sys_edges e ON e.from_node_id = w.path[array_length(w.path, 1)]
   WHERE w.hops < p_max AND e.kind = ANY (p_kinds) AND NOT e.to_node_id = ANY (w.path)
     AND w.path[array_length(w.path, 1)] <> p_to
)
SELECT hops, path FROM w
 WHERE path[array_length(path, 1)] = p_to
   AND hops = (SELECT min(hops) FROM w WHERE path[array_length(path, 1)] = p_to)
$function$
;

