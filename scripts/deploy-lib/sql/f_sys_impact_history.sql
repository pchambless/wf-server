CREATE OR REPLACE FUNCTION deployment.f_sys_impact_history(p_node integer, p_max integer DEFAULT 6)
 RETURNS TABLE(depth integer, layer text, kind text, obj text, last_commit timestamp without time zone, last_task integer, subject text, commits bigint)
 LANGUAGE sql
 STABLE
AS $function$
SELECT i.depth, i.layer, i.kind, i.obj, l.last_commit, l.last_task, l.subject, l.commits
  FROM deployment.f_sys_impact(p_node, p_max) i
  LEFT JOIN deployment.vw_sys_node_last_change l ON l.node_id = i.node_id
 ORDER BY i.depth, i.layer, i.obj
$function$
;

