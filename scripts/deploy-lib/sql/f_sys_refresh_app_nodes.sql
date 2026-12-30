CREATE OR REPLACE FUNCTION deployment.f_sys_refresh_app_nodes()
 RETURNS integer
 LANGUAGE plpgsql
AS $function$
DECLARE v_root int; v_area int; v_n int;
BEGIN
  PERFORM deployment.f_sys_app_collect();

  INSERT INTO deployment.sys_node AS s (layer, kind, scope, name, source)
  VALUES ('app', 'area', '', 'apps', 'app_scan')
  ON CONFLICT (layer, kind, scope, name) DO UPDATE SET last_seen = now(), deleted_at = NULL;
  SELECT id INTO v_root FROM deployment.sys_node WHERE layer = 'system' AND kind = 'system' AND name = 'whatsfresh';
  SELECT id INTO v_area FROM deployment.sys_node WHERE layer = 'app' AND kind = 'area' AND name = 'apps';
  UPDATE deployment.sys_node SET parent_id = v_root WHERE id = v_area AND parent_id IS DISTINCT FROM v_root;

  WITH objs AS (
    SELECT 'app' AS kind, '' AS scope, x.sch AS name,
           jsonb_strip_nulls(jsonb_build_object('app_key', a.app_key, 'domain', a.domain,
             'pages', (SELECT count(*) FROM _ap p WHERE p.sch = x.sch),
             'templates', (SELECT count(*) FROM _at t WHERE t.sch = x.sch))) AS attrs
      FROM (SELECT DISTINCT sch FROM _at) x
      LEFT JOIN LATERAL (SELECT app_key, domain FROM app_engine.apps WHERE schema_name = x.sch
                          ORDER BY deleted_at NULLS FIRST LIMIT 1) a ON true
    UNION ALL
    SELECT 'page', p.sch, p.name,
           p.attrs || jsonb_build_object('action_types',
             (SELECT coalesce(jsonb_agg(DISTINCT v), '[]') FROM _ac c,
                     jsonb_path_query(coalesce(c.actions, '{}'), 'strict $.**.action') v
               WHERE c.sch = p.sch AND c.page_id = p.page_id))
      FROM _ap p
    UNION ALL
    SELECT 'template', t.sch, t.name, t.attrs FROM _at t
  ), up AS (
    INSERT INTO deployment.sys_node AS s (layer, kind, scope, name, attrs, source)
    SELECT 'app', kind, scope, name, attrs, 'app_scan' FROM objs
    ON CONFLICT (layer, kind, scope, name) DO UPDATE
       SET attrs = EXCLUDED.attrs, last_seen = now(), deleted_at = NULL,
           updated_at = CASE WHEN s.attrs IS DISTINCT FROM EXCLUDED.attrs OR s.deleted_at IS NOT NULL THEN now() ELSE s.updated_at END,
           updated_by = CASE WHEN s.attrs IS DISTINCT FROM EXCLUDED.attrs OR s.deleted_at IS NOT NULL THEN 'f_sys_refresh_app' ELSE s.updated_by END
    RETURNING 1)
  SELECT count(*) INTO v_n FROM up;

  CREATE TEMP TABLE _an ON COMMIT DROP AS
  SELECT id, kind, scope, name, (attrs->>'template_id')::int AS tpl_id, (attrs->>'page_id')::int AS page_id
    FROM deployment.sys_node WHERE layer = 'app' AND last_seen = now();

  -- page -> template: layout, component, and template names named in page/component JSON (form_template, report lists ...)
  CREATE TEMP TABLE _ae (f int, t int, kind text, via text) ON COMMIT DROP;
  INSERT INTO _ae
  SELECT pn.id, tn.id, 'renders', 'layout' FROM _ap p
    JOIN _an pn ON pn.kind = 'page' AND pn.scope = p.sch AND pn.page_id = p.page_id
    JOIN _an tn ON tn.kind = 'template' AND tn.scope = p.sch AND tn.tpl_id = p.layout_id
  UNION ALL
  SELECT pn.id, tn.id, 'renders', 'component' FROM _ac c
    JOIN _an pn ON pn.kind = 'page' AND pn.scope = c.sch AND pn.page_id = c.page_id
    JOIN _an tn ON tn.kind = 'template' AND tn.scope = c.sch AND tn.tpl_id = c.tpl_id
  UNION ALL
  SELECT pn.id, tn.id, 'renders', 'named' FROM (
      SELECT sch, page_id, refs FROM _ap UNION ALL SELECT sch, page_id, refs FROM _ac) r
    JOIN _an pn ON pn.kind = 'page' AND pn.scope = r.sch AND pn.page_id = r.page_id,
    jsonb_path_query(r.refs, 'strict $.** ? (@.type() == "string")') v
    JOIN _an tn ON tn.kind = 'template' AND tn.name = v #>> '{}'
   WHERE tn.scope = r.sch;
  -- template -> template: another template's name quoted in its html
  INSERT INTO _ae
  SELECT fn.id, tn.id, 'renders', 'html' FROM _at a
    JOIN _an fn ON fn.kind = 'template' AND fn.scope = a.sch AND fn.tpl_id = a.tpl_id
    JOIN _an tn ON tn.kind = 'template' AND tn.scope = a.sch AND tn.id <> fn.id
   WHERE strpos(a.html, tn.name) > 0
     AND a.html ~ ('(["'';]|&quot;)' || regexp_replace(tn.name, '([.\-])', '\\\1', 'g') || '(["'';&])');

  -- parents: app -> area; page -> app; template -> its only page, else app
  UPDATE deployment.sys_node n SET parent_id = v_area
    FROM _an a WHERE a.id = n.id AND a.kind = 'app' AND n.parent_id IS DISTINCT FROM v_area;
  UPDATE deployment.sys_node n SET parent_id = ap.id
    FROM _an a JOIN _an ap ON ap.kind = 'app' AND ap.name = a.scope
   WHERE a.id = n.id AND a.kind = 'page' AND n.parent_id IS DISTINCT FROM ap.id;
  WITH users AS (
    SELECT tn.id, min(e.f) AS page_node, count(DISTINCT e.f) AS n_pages,
           bool_or(fn.kind = 'template') AS used_by_template
      FROM _an tn LEFT JOIN _ae e ON e.t = tn.id LEFT JOIN _an fn ON fn.id = e.f
     WHERE tn.kind = 'template' GROUP BY tn.id)
  UPDATE deployment.sys_node n
     SET parent_id = CASE WHEN u.n_pages = 1 AND NOT coalesce(u.used_by_template, false) THEN u.page_node ELSE ap.id END
    FROM users u JOIN _an a ON a.id = u.id JOIN _an ap ON ap.kind = 'app' AND ap.name = a.scope
   WHERE n.id = u.id
     AND n.parent_id IS DISTINCT FROM CASE WHEN u.n_pages = 1 AND NOT coalesce(u.used_by_template, false) THEN u.page_node ELSE ap.id END;

  UPDATE deployment.sys_node SET deleted_at = now(), updated_at = now(), updated_by = 'f_sys_refresh_app'
   WHERE layer = 'app' AND deleted_at IS NULL AND last_seen < now();
  RETURN v_n;
END
$function$
;

