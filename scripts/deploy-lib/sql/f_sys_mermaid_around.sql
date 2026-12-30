CREATE OR REPLACE FUNCTION deployment.f_sys_mermaid_around(p_node_id integer)
 RETURNS text
 LANGUAGE sql
 STABLE
AS $function$
WITH e AS (
  SELECT from_node_id f, to_node_id t, kind FROM deployment.vw_sys_edges
   WHERE p_node_id IN (from_node_id, to_node_id)
), ids AS (SELECT p_node_id AS id UNION SELECT f FROM e UNION SELECT t FROM e)
SELECT 'flowchart LR' || E'\n' ||
  (SELECT string_agg(format('  n%s["%s<br/><small>%s</small>"]', n.id,
           replace(n.scope || CASE WHEN n.scope <> '' THEN '.' ELSE '' END || coalesce(n.attrs->>'proname' || '()', n.name), '"', '#quot;'), n.kind)
           || CASE WHEN n.id = p_node_id THEN ':::focus' ELSE '' END, E'\n' ORDER BY n.kind, n.name)
     FROM deployment.sys_node n JOIN ids USING (id)) || E'\n' ||
  coalesce((SELECT string_agg(format('  n%s -->|%s| n%s', f, kind, t), E'\n' ORDER BY f, t, kind) FROM e), '') ||
  E'\n  classDef focus stroke-width:3px'
$function$
;

