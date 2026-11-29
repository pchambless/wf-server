CREATE OR REPLACE FUNCTION studio.f_hydrate_preview(p_template_name text, p_email text, p_overrides jsonb DEFAULT NULL::jsonb)
 RETURNS json
 LANGUAGE plpgsql
AS $function$
-- Run one template's hydrate exactly as a page does (task 950), e.g. in DBeaver:
--   SELECT studio.f_hydrate_preview('ingredient_batches_grid', 'someone@example.com');
--   SELECT studio.f_hydrate_preview('rpt_batch_counts_body', 'someone@example.com', '{"batch_month":"2026-10"}');
-- Overrides reach only templates that read _ctx.c, not ones that still call c_getval().
-- plpgsql, not sql, so creating it never depends on f_hydrate_run existing first (deploy order).
BEGIN
  RETURN (SELECT studio.f_hydrate_run(p_email, r.hydrate, p_overrides)
            FROM studio.tf_template_router('wf-server', p_template_name) r);
END
$function$
;

