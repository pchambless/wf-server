CREATE OR REPLACE FUNCTION deployment.f_sys_app_collect()
 RETURNS void
 LANGUAGE plpgsql
AS $function$
DECLARE s text;
BEGIN
  CREATE TEMP TABLE _at (sch text, tpl_id int, name text, hydrate text, html text, attrs jsonb) ON COMMIT DROP;
  CREATE TEMP TABLE _ap (sch text, page_id int, name text, layout_id int, refs jsonb, attrs jsonb) ON COMMIT DROP;
  CREATE TEMP TABLE _ac (sch text, page_id int, tpl_id int, comp text, refs jsonb, actions jsonb) ON COMMIT DROP;
  FOR s IN SELECT t.table_schema FROM information_schema.tables t
            WHERE t.table_name = 'html_templates'
              AND EXISTS (SELECT 1 FROM information_schema.tables p WHERE p.table_schema = t.table_schema AND p.table_name = 'pages')
              AND EXISTS (SELECT 1 FROM information_schema.tables c WHERE c.table_schema = t.table_schema AND c.table_name = 'page_components')
  LOOP
    EXECUTE format($q$INSERT INTO _at SELECT %L, id, name, hydrate, html,
        jsonb_strip_nulls(jsonb_build_object('template_id', id, 'renderer', n8n, 'active', active, 'platform', platform,
                                             'has_hydrate', coalesce(hydrate, '') <> ''))
      FROM %I.html_templates$q$, s, s);
    EXECUTE format($q$INSERT INTO _ap SELECT %L, p.id, p.page_name, p.template_id,
        jsonb_build_object('data', p.data, 'table_config', p.table_config,
                           'form_template', to_jsonb(p)->'form_template', 'grid_template', to_jsonb(p)->'grid_template'),
        jsonb_strip_nulls(jsonb_build_object('page_id', p.id, 'group', p.group_name))
      FROM %I.pages p WHERE p.deleted_at IS NULL$q$, s, s);
    EXECUTE format($q$INSERT INTO _ac SELECT %L, c.page_id, c.html_template_id, c.comp_name,
        jsonb_build_object('data', c.data, 'actions', c.actions), c.actions
      FROM %I.page_components c WHERE c.deleted_at IS NULL$q$, s, s);
  END LOOP;
END
$function$
;

