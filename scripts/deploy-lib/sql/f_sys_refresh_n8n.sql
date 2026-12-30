CREATE OR REPLACE FUNCTION deployment.f_sys_refresh_n8n()
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
DECLARE v_nodes int; v_edges int;
BEGIN
  v_nodes := deployment.f_sys_refresh_n8n_nodes();
  v_edges := deployment.f_sys_refresh_n8n_edges();
  RETURN jsonb_build_object('nodes_seen', v_nodes, 'edges_seen', v_edges,
    'nodes_retired', (SELECT count(*) FROM deployment.sys_node WHERE layer = 'n8n' AND deleted_at = now()),
    'edges_retired', (SELECT count(*) FROM deployment.sys_edge WHERE source = 'n8n_db' AND deleted_at = now()));
END
$function$
;

