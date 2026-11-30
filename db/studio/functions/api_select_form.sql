CREATE OR REPLACE FUNCTION studio.api_select_form(p_template_name text, p_current_value integer, p_field_name text DEFAULT NULL::text)
 RETURNS text
 LANGUAGE plpgsql
 STABLE
AS $function$
DECLARE
  v_template_id int;
  v_comp_name text;
  v_template_title text;
  v_hydrate text;
  v_field_name text;
  v_options_html text;
  v_select_html text;
  v_html text;
BEGIN
  -- Get template info
  SELECT ht.id, ht.title, ht.hydrate
  INTO v_template_id, v_template_title, v_hydrate
  FROM studio.html_templates ht
  WHERE ht.name = p_template_name;

  IF v_template_id IS NULL THEN
    RAISE EXCEPTION 'Template % not found', p_template_name;
  END IF;

  -- Get comp_name from page_components (global, page_id=0)
  SELECT pc.comp_name
  INTO v_comp_name
  FROM studio.page_components pc
  WHERE pc.html_template_id = v_template_id
    AND pc.page_id = 0
    AND pc.deleted_at IS NULL
  LIMIT 1;

  IF v_comp_name IS NULL THEN
    RAISE EXCEPTION 'Page component for template % not found', p_template_name;
  END IF;

  -- Use the field name passed from the form token (e.g., f_measure_id)
  -- Falls back to comp_name if not provided
  v_field_name := COALESCE(p_field_name, v_comp_name);

  -- Preserve the row currently referenced by this form field even if it has since
  -- been soft-deleted (deleted_at set) elsewhere. Transaction-local only (is_local
  -- = true via set_config) - never touches whatsfresh.context_store, so it cannot
  -- leak into or overwrite any other page/session state. Source api_X() functions
  -- opt in via: OR id::text = current_setting('whatsfresh.dd_preserve_id', true)
  PERFORM set_config('whatsfresh.dd_preserve_id', COALESCE(p_current_value::text, ''), true);

  -- Build options HTML by executing the hydrate query (task 971).
  -- The template runs inside the same _ctx CTE as studio.f_hydrate_run, so a dropdown can read
  -- (SELECT c->>'account_id' FROM _ctx) and opt in to tf_ functions (stateless Stage 2).
  -- The caller (hydrate-guide, styled-html) sets app.current_email in the same statement.
  -- One dynamic statement, planned per call: the old FOR v_rec loop cached the plan for
  -- v_rec.label per connection and failed when the next dropdown's label had another type
  -- (text vs varchar). row_number() OVER () keeps the template's own row order.
  EXECUTE format(
    'WITH _ctx AS MATERIALIZED (SELECT whatsfresh.c_context() AS c) '
    'SELECT string_agg(''<option value="'' || t.value || ''"'' '
    '                  || CASE WHEN t.value = $1 THEN '' selected'' ELSE '''' END '
    '                  || ''>'' || t.label || ''</option>'', '''' ORDER BY t.rn) '
    'FROM (SELECT h.*, row_number() OVER () AS rn FROM (%s) h) t', v_hydrate)
    INTO v_options_html USING p_current_value;
  v_options_html := coalesce(v_options_html, '');

  -- Build select element with field name for form submission
  v_select_html := '<select id="' || v_comp_name || '" name="' || v_field_name || '">';
  v_select_html := v_select_html || v_options_html || '</select>';

  -- Build final HTML: label + select
  v_html := '<div class="dropdown-label">' || COALESCE(v_template_title, p_template_name) || '</div>' || v_select_html;

  RETURN v_html;
END;
$function$
;

