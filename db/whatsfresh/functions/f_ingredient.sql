CREATE OR REPLACE FUNCTION whatsfresh.f_ingredient(in_id integer)
 RETURNS text
 LANGUAGE sql
 STABLE
AS $function$
    -- Name of a recipe ingredient. Task 1048: any entity, not only bought (Shop) ones, since a product
    -- from a line ticked Used as ingredient (a brine made in-house) can be a recipe ingredient too.
    SELECT name FROM whatsfresh.entities WHERE id = in_id;
$function$
;

