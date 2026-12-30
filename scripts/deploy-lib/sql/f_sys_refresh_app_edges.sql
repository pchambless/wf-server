CREATE OR REPLACE FUNCTION deployment.f_sys_refresh_app_edges()
 RETURNS integer
 LANGUAGE plpgsql
AS $function$
DECLARE v_n int;
BEGIN
  CREATE TEMP TABLE _adb ON COMMIT DROP AS
  SELECT id, kind, scope, name, attrs->>'proname' AS proname
    FROM deployment.sys_node WHERE layer = 'db' AND deleted_at IS NULL
     AND kind IN ('table','view','matview','function','procedure');

  -- template hydrate SQL -> db objects. All template SQL is schema-qualified and runs with search_path "$user", public
  -- (checked 2026-11-21), so the qualified-name scan is enough.
  CREATE TEMP TABLE _ar ON COMMIT DROP AS
  SELECT tn.id, r.scope, r.obj, r.verb
    FROM _at a JOIN _an tn ON tn.kind = 'template' AND tn.scope = a.sch AND tn.tpl_id = a.tpl_id,
         deployment.f_sys_sql_refs(a.hydrate) r
   WHERE coalesce(a.hydrate, '') <> '';

  INSERT INTO _ae
  SELECT DISTINCT r.id, d.id, 'writes', NULL FROM _ar r
    JOIN _adb d ON d.scope = r.scope AND d.name = r.obj AND d.kind IN ('table','view','matview')
   WHERE r.verb = 'writes';
  INSERT INTO _ae
  SELECT DISTINCT r.id, d.id, CASE WHEN d.kind IN ('function','procedure') THEN 'calls' ELSE 'reads' END, NULL
    FROM _ar r JOIN _adb d ON d.scope = r.scope
     AND (d.name = r.obj AND d.kind IN ('table','view','matview') OR d.proname = r.obj AND d.kind IN ('function','procedure'))
   WHERE r.verb = 'ref'
     AND NOT EXISTS (SELECT 1 FROM _ae x WHERE x.f = r.id AND x.t = d.id AND x.kind = 'writes');

  -- known dynamic readers: app_engine.f_html_styled / f_css read <schema>.html_templates / <schema>.css through format(%I)
  INSERT INTO _ae
  SELECT DISTINCT fn.id, tb.id, 'reads', 'format(%I) per app schema'
    FROM _an ap
    JOIN _adb fn ON fn.scope = 'app_engine' AND fn.kind = 'function' AND fn.proname IN ('f_html_styled', 'f_css')
    JOIN _adb tb ON tb.scope = ap.name AND tb.kind = 'table'
     AND tb.name = CASE fn.proname WHEN 'f_html_styled' THEN 'html_templates' ELSE 'css' END
   WHERE ap.kind = 'app';

  -- the servers that render each app
  INSERT INTO _ae
  SELECT i.id, ap.id, 'hosts', NULL
    FROM (VALUES ('studio', 'wf-server'), ('support', 'support-app')) m(sch, srv)
    JOIN _an ap ON ap.kind = 'app' AND ap.name = m.sch
    JOIN deployment.sys_node i ON i.layer = 'infra' AND i.kind = 'app' AND i.name = m.srv AND i.deleted_at IS NULL;

  WITH agg AS (
    SELECT f, t, kind,
           CASE WHEN count(via) > 0 THEN jsonb_build_object('via', jsonb_agg(DISTINCT via) FILTER (WHERE via IS NOT NULL))
                ELSE '{}'::jsonb END AS attrs
      FROM _ae WHERE f <> t GROUP BY 1, 2, 3
  ), up AS (
    INSERT INTO deployment.sys_edge AS s (from_node_id, to_node_id, kind, attrs, source)
    SELECT f, t, kind, attrs, 'app_scan' FROM agg
    ON CONFLICT (from_node_id, to_node_id, kind) DO UPDATE
       SET attrs = EXCLUDED.attrs, source = EXCLUDED.source, last_seen = now(), deleted_at = NULL,
           updated_at = CASE WHEN s.attrs IS DISTINCT FROM EXCLUDED.attrs OR s.deleted_at IS NOT NULL THEN now() ELSE s.updated_at END,
           updated_by = CASE WHEN s.attrs IS DISTINCT FROM EXCLUDED.attrs OR s.deleted_at IS NOT NULL THEN 'f_sys_refresh_app' ELSE s.updated_by END
    RETURNING 1)
  SELECT count(*) INTO v_n FROM up;

  UPDATE deployment.sys_edge e SET deleted_at = now(), updated_at = now(), updated_by = 'f_sys_refresh_app'
   WHERE e.deleted_at IS NULL
     AND ((e.source = 'app_scan' AND e.last_seen < now())
       OR EXISTS (SELECT 1 FROM deployment.sys_node n WHERE n.id IN (e.from_node_id, e.to_node_id) AND n.deleted_at IS NOT NULL));
  RETURN v_n;
END
$function$
;

