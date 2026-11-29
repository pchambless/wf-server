CREATE OR REPLACE FUNCTION studio.f_restricted_templates()
 RETURNS TABLE(template_name text)
 LANGUAGE sql
 STABLE
AS $function$
  -- Task 947: set-based. Same rule as before (a template is restricted when it belongs to at least one page
  -- and every page it belongs to has a menu visibility), but the template -> page map is built once for all
  -- templates instead of calling f_template_pages twice per template, and each page's visibility is read once.
  -- The three parts below mirror studio.f_template_pages; keep them in step with it.
  WITH tp AS (
    SELECT ht.name AS template_name, pc.page_id
      FROM studio.page_components pc JOIN studio.html_templates ht ON ht.id = pc.html_template_id
     WHERE pc.deleted_at IS NULL
    UNION
    SELECT t.name, vp.page_id
      FROM studio.vw_pages vp CROSS JOIN LATERAL (VALUES (vp.form_template), (vp.grid_template)) t(name)
     WHERE t.name IS NOT NULL
    UNION
    SELECT t.name, ag.page_id
      FROM studio.action_components ac JOIN studio.action_groups ag ON ag.id = ac.group_id
     CROSS JOIN LATERAL jsonb_array_elements_text(CASE WHEN jsonb_typeof(ac.actions->'templates') = 'array'
                                                       THEN ac.actions->'templates' ELSE '[]'::jsonb END) t(name)
     WHERE ac.action_type = 'open_report' AND ac.deleted_at IS NULL AND ag.deleted_at IS NULL
  ),
  vis AS MATERIALIZED (
    SELECT p.page_id, studio.f_page_visibility(p.page_id) AS visibility FROM (SELECT DISTINCT page_id FROM tp) p
  )
  SELECT ht.name FROM studio.html_templates ht
   WHERE EXISTS (SELECT 1 FROM tp WHERE tp.template_name = ht.name)
     AND NOT EXISTS (SELECT 1 FROM tp JOIN vis ON vis.page_id IS NOT DISTINCT FROM tp.page_id
                      WHERE tp.template_name = ht.name AND vis.visibility IS NULL)
$function$
;

