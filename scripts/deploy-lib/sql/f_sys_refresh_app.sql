CREATE OR REPLACE FUNCTION deployment.f_sys_refresh_app()
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
DECLARE v_nodes int; v_edges int;
BEGIN
  v_nodes := deployment.f_sys_refresh_app_nodes();
  v_edges := deployment.f_sys_refresh_app_edges();
  RETURN jsonb_build_object(
    'nodes_seen', v_nodes, 'edges_seen', v_edges,
    'nodes_new',     (SELECT count(*) FROM deployment.sys_node WHERE layer = 'app' AND first_seen = now()),
    'nodes_retired', (SELECT count(*) FROM deployment.sys_node WHERE layer = 'app' AND deleted_at = now()),
    'edges_new',     (SELECT count(*) FROM deployment.sys_edge WHERE source = 'app_scan' AND first_seen = now()),
    'edges_retired', (SELECT count(*) FROM deployment.sys_edge WHERE source = 'app_scan' AND deleted_at = now()));
END
$function$
;

