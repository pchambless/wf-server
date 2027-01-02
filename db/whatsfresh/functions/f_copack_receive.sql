CREATE OR REPLACE FUNCTION whatsfresh.f_copack_receive(p_account_id integer, p_email text, p_data jsonb, p_user text)
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
-- Task 1183: one Save of the Co-Pack & Resell page. Records a finished product received from a co-packer or another
-- maker as an ingredient batch, makes the product batch and maps the two. Everything or nothing: any refusal
-- raises, and the exception block undoes what was written. Called by the page's branch in the shared save function,
-- which has already set the account from the signed-in caller; the caller is checked again here.
-- copack_pick: the choice list of the form. Positive = a Purchase Type (first delivery of the product);
-- negative = one of the product's Co-Pack or Resell ingredients. Task 1204: the type is picked at the top of the page,
-- so a choice that no longer fits the product (someone else saved meanwhile) is refused, never ignored.
DECLARE
  v_product   whatsfresh.entities%ROWTYPE;
  v_shop      whatsfresh.batches%ROWTYPE;
  v_prod      whatsfresh.batches%ROWTYPE;
  v_type      record;
  v_other     record;
  v_linked    integer[];
  v_ingr      integer;
  v_line      integer;
  v_pick      integer;
  v_number    text := nullif(btrim(p_data ->> 'batch_number'), '');
  v_own       text := nullif(btrim(p_data ->> 'own_number'), '');
  v_use_own   boolean := coalesce(p_data ->> 'number_choice', 'same') = 'own';
  v_more      boolean := coalesce(p_data ->> 'more_of_batch', 'false') = 'true';
  v_ours      text;
  v_name      text;
  v_date      date;
  v_best      date;
  v_qty       numeric;
  v_amount    numeric;
  v_total     numeric;
  v_new_qty   numeric;
  v_price     numeric;
  v_measure   integer;
  v_supplier  integer;
  v_unit      text;
  v_note      text;
  v_count     integer;
  c_num       constant text := '^([0-9]+\.?[0-9]*|\.[0-9]+)$';
  c_date      constant text := '^[0-9]{4}-[0-9]{2}-[0-9]{2}$';
BEGIN
  IF NOT whatsfresh.f_can_access_account(p_email, p_account_id) THEN
    RETURN jsonb_build_object('success', false, 'error', 'Not allowed');
  END IF;

  BEGIN
    -- One save at a time per account, so two people cannot both be "first".
    PERFORM pg_advisory_xact_lock(hashtext('copack_receive'), p_account_id);

    -- What was typed
    IF v_number IS NULL THEN RAISE EXCEPTION 'Enter the batch number as printed.'; END IF;
    IF coalesce(p_data ->> 'event_date', '') !~ c_date THEN RAISE EXCEPTION 'Enter the date received.'; END IF;
    IF coalesce(p_data ->> 'best_by_date', '') !~ (c_date || '|^$') THEN RAISE EXCEPTION 'Best By Date is not a date.'; END IF;
    IF coalesce(p_data ->> 'quantity', '') !~ c_num OR (p_data ->> 'quantity')::numeric <= 0 THEN RAISE EXCEPTION 'Enter a quantity above zero.'; END IF;
    IF coalesce(p_data ->> 'amount_paid', '') !~ c_num THEN RAISE EXCEPTION 'Enter the amount paid (0 if there was none).'; END IF;
    v_date   := (p_data ->> 'event_date')::date;
    v_best   := nullif(p_data ->> 'best_by_date', '')::date;
    v_qty    := (p_data ->> 'quantity')::numeric;
    v_amount := round((p_data ->> 'amount_paid')::numeric, 2);
    v_pick   := CASE WHEN p_data ->> 'copack_pick' ~ '^-?[0-9]{1,9}$' THEN (p_data ->> 'copack_pick')::integer END;

    SELECT e.* INTO v_product FROM whatsfresh.entities e
     WHERE e.id = CASE WHEN p_data ->> 'product_id' ~ '^[0-9]{1,9}$' THEN (p_data ->> 'product_id')::integer END
       AND e.account_id = p_account_id AND e.entity_kind = 'Prod' AND e.deleted_at IS NULL;
    IF NOT FOUND THEN RAISE EXCEPTION 'Pick a product first.'; END IF;

    SELECT l.id INTO v_supplier FROM whatsfresh.locations l
     WHERE l.id = CASE WHEN p_data ->> 'location_id' ~ '^[0-9]{1,9}$' THEN (p_data ->> 'location_id')::integer END
       AND l.account_id IN (p_account_id, 0) AND l.deleted_at IS NULL;
    IF NOT FOUND THEN RAISE EXCEPTION 'Pick the supplier.'; END IF;

    SELECT m.id, m.name INTO v_measure, v_unit FROM whatsfresh.measures m
     WHERE m.id = CASE WHEN p_data ->> 'measure_id' ~ '^[0-9]{1,9}$' THEN (p_data ->> 'measure_id')::integer END
       AND m.account_id IN (p_account_id, 0) AND m.deleted_at IS NULL;
    IF NOT FOUND THEN RAISE EXCEPTION 'Pick the measure.'; END IF;

    -- The Co-Pack or Resell ingredient behind the product. It is remembered as a line of the product's recipe.
    SELECT array_agg(i.id ORDER BY i.id) INTO v_linked
      FROM whatsfresh.product_recipes r
      JOIN whatsfresh.entities i ON i.id = r.ingredient_id AND i.entity_kind = 'Shop' AND i.deleted_at IS NULL AND i.account_id = p_account_id
      JOIN whatsfresh.entity_types t ON t.id = i.entity_type_id AND t.used_for IN ('Co-Pack', 'Resell')
     WHERE r.product_id = v_product.id AND r.deleted_at IS NULL;

    IF v_linked IS NOT NULL AND v_pick > 0 THEN
      SELECT max(t.name) INTO v_name FROM whatsfresh.entities i JOIN whatsfresh.entity_types t ON t.id = i.entity_type_id WHERE i.id = ANY (v_linked);
      IF NOT EXISTS (SELECT 1 FROM whatsfresh.entities i WHERE i.id = ANY (v_linked) AND i.entity_type_id = v_pick) THEN
        RAISE EXCEPTION '% is already received under %. Pick that Purchase Type at the top.', v_product.name, v_name;
      END IF;
    ELSIF v_pick < 0 AND NOT (-v_pick = ANY (coalesce(v_linked, '{}'))) THEN
      RAISE EXCEPTION 'The recipe of % has changed. Pick the product again at the top.', v_product.name;
    END IF;

    IF cardinality(v_linked) = 1 THEN
      v_ingr := v_linked[1];
    ELSIF cardinality(v_linked) > 1 THEN
      IF v_pick IS NULL OR NOT (-v_pick = ANY (v_linked)) THEN
        RAISE EXCEPTION '% has more than one Co-Pack or Resell item in its recipe. Pick which one came in.', v_product.name;
      END IF;
      v_ingr := -v_pick;
    ELSE
      SELECT t.id, t.name, t.used_for INTO v_type FROM whatsfresh.entity_types t
       WHERE t.id = v_pick AND t.account_id = p_account_id AND t.entity_kind = 'Shop'
         AND t.used_for IN ('Co-Pack', 'Resell') AND t.deleted_at IS NULL;
      IF NOT FOUND THEN RAISE EXCEPTION 'First delivery of %: pick the Purchase Type at the top of the page.', v_product.name; END IF;

      v_name := v_product.name || ' (' || v_type.used_for || ')';
      -- The maker may have set the ingredient up already, under the product's own name.
      SELECT i.id INTO v_ingr FROM whatsfresh.entities i
       WHERE i.account_id = p_account_id AND i.entity_kind = 'Shop' AND i.entity_type_id = v_type.id
         AND i.deleted_at IS NULL AND lower(btrim(i.name)) IN (lower(v_name), lower(btrim(v_product.name)))
       ORDER BY lower(btrim(i.name)) = lower(v_name) DESC, i.id LIMIT 1;
      IF v_ingr IS NULL THEN
        SELECT i.id, i.deleted_at, t.name AS type_name INTO v_other
          FROM whatsfresh.entities i JOIN whatsfresh.entity_types t ON t.id = i.entity_type_id
         WHERE i.account_id = p_account_id AND i.entity_kind = 'Shop' AND i.name = v_name;
        IF FOUND AND v_other.deleted_at IS NULL THEN
          RAISE EXCEPTION 'The ingredient % already exists under %. Pick that Purchase Type, or add the ingredient to the recipe on Recipes.', v_name, v_other.type_name;
        ELSIF FOUND THEN
          UPDATE whatsfresh.entities SET deleted_at = NULL, deleted_by = NULL, entity_type_id = v_type.id, updated_at = now(), updated_by = p_user
           WHERE id = v_other.id RETURNING id INTO v_ingr;
        ELSE
          INSERT INTO whatsfresh.entities (account_id, name, entity_kind, entity_type_id, default_measure_id, default_location_id, best_by_days, default_unit_quantity, created_at, created_by)
          VALUES (p_account_id, v_name, 'Shop', v_type.id, v_measure, v_supplier, v_product.best_by_days, 1, now(), p_user)
          RETURNING id INTO v_ingr;
        END IF;
      END IF;

      -- A line dropped from this recipe earlier comes back; otherwise a new first line.
      SELECT r.id INTO v_line FROM whatsfresh.product_recipes r
       WHERE r.product_id = v_product.id AND r.ingredient_id = v_ingr AND r.deleted_at IS NOT NULL ORDER BY r.id DESC LIMIT 1;
      IF FOUND THEN
        UPDATE whatsfresh.product_recipes SET deleted_at = NULL, deleted_by = NULL, updated_at = now(), updated_by = p_user WHERE id = v_line;
      ELSE
        INSERT INTO whatsfresh.product_recipes (product_id, ingredient_id, measure_id, ingredient_order, quantity, created_at, created_by)
        SELECT v_product.id, v_ingr, coalesce(v_product.default_measure_id, v_measure),
               greatest(coalesce(min(r.ingredient_order) - 1, 10), 0), coalesce(nullif(v_product.recipe_quantity, 0), 1), now(), p_user
          FROM whatsfresh.product_recipes r WHERE r.product_id = v_product.id AND r.deleted_at IS NULL;
      END IF;
    END IF;

    -- The delivery: is the printed number already here?
    SELECT b.* INTO v_shop FROM whatsfresh.batches b
     WHERE b.account_id = p_account_id AND b.entity_kind = 'Shop' AND b.deleted_at IS NULL
       AND upper(btrim(b.batch_number)) = upper(v_number)
     ORDER BY (b.entity_id = v_ingr) DESC, b.event_date DESC NULLS LAST LIMIT 1;

    IF v_shop.id IS NOT NULL AND v_shop.entity_id IS DISTINCT FROM v_ingr THEN
      RAISE EXCEPTION 'Batch number % is already recorded for % (received %). Check the label: the number must be exactly as printed. If the same number really is printed on both, record this one on Ingredient Batches: put the printed number in Vendor Lot and give the batch a number of its own.',
        v_shop.batch_number, (SELECT e.name FROM whatsfresh.entities e WHERE e.id = v_shop.entity_id), coalesce(v_shop.event_date::text, 'no date');
    ELSIF v_shop.id IS NOT NULL AND NOT v_more THEN
      RAISE EXCEPTION 'Batch % of % was already received on % (% %). If more of the same batch came in, tick "More of a batch already received" and save again.',
        v_shop.batch_number, v_product.name, coalesce(v_shop.event_date::text, 'an unknown date'),
        trim_scale(coalesce(v_shop.quantity, 0) * coalesce(nullif(v_shop.unit_quantity, 0), 1)),
        coalesce((SELECT m.name FROM whatsfresh.measures m WHERE m.id = v_shop.measure_id), '');
    ELSIF v_shop.id IS NULL AND v_more THEN
      RAISE EXCEPTION 'No batch % of % has been received yet. Check the number, or clear the "More of a batch already received" tick.', v_number, v_product.name;
    END IF;

    IF v_more THEN
      IF v_shop.measure_id IS DISTINCT FROM v_measure THEN
        RAISE EXCEPTION 'Batch % was received in %. Enter this quantity in the same measure.', v_shop.batch_number,
          coalesce((SELECT m.name FROM whatsfresh.measures m WHERE m.id = v_shop.measure_id), 'no measure');
      END IF;
      IF v_best IS NOT NULL AND v_shop.best_by_date IS NOT NULL AND v_best <> v_shop.best_by_date THEN
        RAISE EXCEPTION 'Batch % has best by date %, not %. Check the number and the date. If the first entry was wrong, fix it on Ingredient Batches.',
          v_shop.batch_number, v_shop.best_by_date, v_best;
      END IF;
      v_note := 'Also received ' || v_date || ': ' || trim_scale(v_qty) || ' ' || v_unit || ', $' || to_char(v_amount, 'FM999999990.00')
        || CASE WHEN v_supplier IS DISTINCT FROM v_shop.location_id THEN ' from ' || (SELECT l.name FROM whatsfresh.locations l WHERE l.id = v_supplier) ELSE '' END;
      -- The first entry may count in packages (10 cases of 12): add in the same count.
      v_new_qty := v_shop.quantity + round(v_qty / coalesce(nullif(v_shop.unit_quantity, 0), 1), 6);
      v_total   := round(v_shop.quantity * coalesce(v_shop.unit_price, 0), 2) + v_amount;
    ELSE
      v_new_qty := v_qty;
      v_total   := v_amount;
    END IF;
    -- The form asks what was paid; the batch keeps a price per unit. Fewest decimals that give the amount back.
    FOR i IN 2..10 LOOP
      v_price := round(v_total / v_new_qty, i);
      EXIT WHEN round(v_price * v_new_qty, 2) = v_total;
    END LOOP;

    IF v_more THEN
      UPDATE whatsfresh.batches
         SET quantity = trim_scale(v_new_qty), unit_price = v_price, best_by_date = coalesce(best_by_date, v_best),
             comments = concat_ws(E'\n', nullif(btrim(comments), ''), v_note), updated_at = now(), updated_by = p_user
       WHERE id = v_shop.id RETURNING * INTO v_shop;
    ELSE
      -- Entered before and deleted: the row still holds the number, so it is used again with the new details.
      UPDATE whatsfresh.batches
         SET batch_number = v_number, quantity = v_new_qty, event_date = v_date, measure_id = v_measure, location_id = v_supplier, lot_number = NULL,
             unit_quantity = 1, unit_price = v_price, brand_id = NULL, best_by_date = v_best, comments = NULL, available = true,
             deleted_at = NULL, deleted_by = NULL, updated_at = now(), updated_by = p_user
       WHERE account_id = p_account_id AND entity_kind = 'Shop' AND entity_id = v_ingr AND batch_number = v_number AND deleted_at IS NOT NULL
      RETURNING * INTO v_shop;
      IF v_shop.id IS NULL THEN
        INSERT INTO whatsfresh.batches (account_id, entity_kind, entity_id, batch_number, quantity, event_date, measure_id, location_id, unit_quantity, unit_price, best_by_date, created_at, created_by)
        VALUES (p_account_id, 'Shop', v_ingr, v_number, v_new_qty, v_date, v_measure, v_supplier, 1, v_price, v_best, now(), p_user)
        RETURNING * INTO v_shop;
      END IF;
    END IF;

    -- Our batch number
    v_ours := CASE WHEN v_use_own THEN v_own ELSE v_number END;
    IF v_ours IS NULL THEN
      IF v_more THEN   -- left blank on a second delivery: the batch it went into, if there is just one
        SELECT count(*), max(p.batch_number) INTO v_count, v_ours
          FROM whatsfresh.lineage l JOIN whatsfresh.batches p ON p.id = l.target_batch_id
         WHERE l.source_batch_id = v_shop.id AND p.entity_id = v_product.id AND p.deleted_at IS NULL;
        IF v_count <> 1 THEN v_ours := NULL; END IF;
      END IF;
      IF v_ours IS NULL THEN RAISE EXCEPTION 'Enter our own batch number, or tick Same as theirs.'; END IF;
    END IF;

    SELECT p.* INTO v_prod FROM whatsfresh.batches p
     WHERE p.account_id = p_account_id AND p.entity_kind = 'Prod' AND p.deleted_at IS NULL
       AND upper(btrim(p.batch_number)) = upper(v_ours)
     ORDER BY (p.entity_id = v_product.id) DESC, p.event_date DESC NULLS LAST LIMIT 1;

    IF v_prod.id IS NOT NULL AND v_prod.entity_id IS DISTINCT FROM v_product.id THEN
      RAISE EXCEPTION 'Our batch number % is already used by % (batch date %). %', v_prod.batch_number,
        (SELECT e.name FROM whatsfresh.entities e WHERE e.id = v_prod.entity_id), coalesce(v_prod.event_date::text, 'none'),
        CASE WHEN v_use_own THEN 'Enter a different number.' ELSE 'Clear Same as theirs and enter a different number.' END;
    ELSIF v_prod.id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM whatsfresh.lineage l WHERE l.source_batch_id = v_shop.id AND l.target_batch_id = v_prod.id) THEN
      RAISE EXCEPTION 'Our batch % of % already exists and did not come from %. Record this delivery on Ingredient Batches, then link the two on Batch Mapping.',
        v_prod.batch_number, v_product.name, v_number;
    ELSIF v_prod.id IS NOT NULL AND v_more THEN
      IF v_prod.measure_id IS DISTINCT FROM v_measure THEN
        RAISE EXCEPTION 'Our batch % is counted in %. Enter this quantity in the same measure.', v_prod.batch_number,
          coalesce((SELECT m.name FROM whatsfresh.measures m WHERE m.id = v_prod.measure_id), 'no measure');
      END IF;
      UPDATE whatsfresh.batches
         SET quantity = trim_scale(coalesce(quantity, 0) + v_qty), best_by_date = coalesce(best_by_date, v_best),
             comments = concat_ws(E'\n', nullif(btrim(comments), ''), v_note), updated_at = now(), updated_by = p_user
       WHERE id = v_prod.id RETURNING * INTO v_prod;
    ELSE
      UPDATE whatsfresh.batches
         SET batch_number = v_ours, quantity = v_qty, event_date = v_date, measure_id = v_measure, location_id = v_supplier,
             best_by_date = v_best, comments = NULL, available = true,
             deleted_at = NULL, deleted_by = NULL, updated_at = now(), updated_by = p_user
       WHERE account_id = p_account_id AND entity_kind = 'Prod' AND entity_id = v_product.id AND batch_number = v_ours AND deleted_at IS NOT NULL
      RETURNING * INTO v_prod;
      IF v_prod.id IS NULL THEN
        INSERT INTO whatsfresh.batches (account_id, entity_kind, entity_id, batch_number, quantity, event_date, measure_id, location_id, best_by_date, created_at, created_by)
        VALUES (p_account_id, 'Prod', v_product.id, v_ours, v_qty, v_date, v_measure, v_supplier, v_best, now(), p_user)
        RETURNING * INTO v_prod;
      END IF;
    END IF;

    INSERT INTO whatsfresh.lineage (account_id, event_type, source_batch_id, target_batch_id, created_at, created_by)
    VALUES (p_account_id, 'Shop->Prod', v_shop.id, v_prod.id, now(), p_user)
    ON CONFLICT (source_batch_id, target_batch_id, event_type) DO NOTHING;

    RETURN jsonb_build_object('success', true, 'mode', CASE WHEN v_more THEN 'update' ELSE 'insert' END,
      'data', jsonb_build_object('id', v_shop.id, 'batch_number', v_shop.batch_number, 'product_batch_id', v_prod.id, 'product_batch_number', v_prod.batch_number));
  EXCEPTION
    WHEN raise_exception THEN
      RETURN jsonb_build_object('success', false, 'error', SQLERRM);
    WHEN OTHERS THEN
      RAISE WARNING 'f_copack_receive: % %', SQLSTATE, SQLERRM;
      RETURN jsonb_build_object('success', false, 'error', 'This delivery could not be saved, and nothing was recorded. Check the entries and try again.');
  END;
END
$function$
;

