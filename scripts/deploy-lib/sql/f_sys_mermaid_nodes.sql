CREATE OR REPLACE FUNCTION deployment.f_sys_mermaid_nodes(p_ids integer[])
 RETURNS text
 LANGUAGE sql
 STABLE
AS $function$
SELECT 'flowchart LR' || E'\n' ||
  (SELECT string_agg(format('  n%s["%s<br/><small>%s %s</small>"]', n.id,
           replace(CASE WHEN n.layer = 'server' THEN n.name
                        ELSE n.scope || CASE WHEN n.scope <> '' THEN '.' ELSE '' END || coalesce(n.attrs->>'proname' || '()', n.name)
                   END, '"', '#quot;'), n.layer, n.kind), E'\n' ORDER BY array_position(p_ids, n.id))
     FROM deployment.sys_node n WHERE n.id = ANY (p_ids)) || E'\n' ||
  coalesce((SELECT string_agg(format('  n%s -->|%s| n%s', e.from_node_id, e.kind, e.to_node_id), E'\n'
                              ORDER BY array_position(p_ids, e.from_node_id))
              FROM deployment.vw_sys_edges e
             WHERE e.from_node_id = ANY (p_ids) AND e.to_node_id = ANY (p_ids)), '')
$function$
;

