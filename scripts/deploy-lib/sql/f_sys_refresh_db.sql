CREATE OR REPLACE FUNCTION deployment.f_sys_refresh_db()
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
DECLARE v_nodes int; v_edges int; v_app jsonb;
BEGIN
  v_nodes := deployment.f_sys_refresh_db_nodes();
  v_edges := deployment.f_sys_refresh_db_edges();
  -- task 904: app-engine pages/templates and their hydrate SQL; needs the db nodes just refreshed
  v_app := deployment.f_sys_refresh_app();
  RETURN jsonb_build_object(
    'nodes_seen', v_nodes, 'edges_seen', v_edges,
    'nodes_new',     (SELECT count(*) FROM deployment.sys_node WHERE layer = 'db' AND first_seen = now()),
    'nodes_retired', (SELECT count(*) FROM deployment.sys_node WHERE layer = 'db' AND deleted_at = now()),
    'edges_new',     (SELECT count(*) FROM deployment.sys_edge WHERE first_seen = now()),
    'edges_retired', (SELECT count(*) FROM deployment.sys_edge WHERE deleted_at = now()),
    'app', v_app);
END
$function$
;

