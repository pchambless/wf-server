CREATE OR REPLACE FUNCTION whatsfresh.f_copack_correct(p_account_id integer, p_email text, p_batch_id integer, p_data jsonb, p_user text)
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
-- Task 1204: Save of a clicked delivery on the Co-Pack & Resell page. Corrects the delivery and our batch made from it,
-- both or neither. A value is carried over to our batch only where the two agreed before (or ours was blank), so a batch
-- date or quantity set on Product Batches is never overwritten. Product and Purchase Type are not changed here.
-- Called by the page's branch in the shared save function; the caller is checked again here.
DECLARE
  d           record;
  v_shop      whatsfresh.batches%ROWTYPE;
  v_other     record;
  v_number    text := nullif(btrim(p_data ->> 'batch_number'), '');
  v_same      boolean := coalesce(p_data ->> 'number_choice', 'own') = 'same';
  v_ours      text;
  v_date      date;
  v_best      date;
  v_qty       numeric;
  v_amount    numeric;
  v_new_qty   numeric;
  v_price     numeric;
  v_measure   integer;
  v_supplier  integer;
  v_same_qty  boolean;
  c_num       constant text := '^([0-9]+\.?[0-9]*|\.[0-9]+)$';
  c_date      constant text := '^[0-9]{4}-[0-9]{2}-[0-9]{2}$';
BEGIN
  IF NOT whatsfresh.f_can_access_account(p_email, p_account_id) THEN
    RETURN jsonb_build_object('success', false, 'error', 'Not allowed');
  END IF;

  BEGIN
    PERFORM pg_advisory_xact_lock(hashtext('copack_receive'), p_account_id);

    IF v_number IS NULL THEN RAISE EXCEPTION 'Enter the batch number as printed.'; END IF;
    v_ours := CASE WHEN v_same THEN v_number ELSE nullif(btrim(p_data ->> 'own_number'), '') END;
    IF v_ours IS NULL THEN RAISE EXCEPTION 'Enter our own batch number, or tick Same as theirs.'; END IF;
    IF coalesce(p_data ->> 'event_date', '') !~ c_date THEN RAISE EXCEPTION 'Enter the date received.'; END IF;
    IF coalesce(p_data ->> 'best_by_date', '') !~ (c_date || '|^$') THEN RAISE EXCEPTION 'Best By Date is not a date.'; END IF;
    IF coalesce(p_data ->> 'quantity', '') !~ c_num OR (p_data ->> 'quantity')::numeric <= 0 THEN RAISE EXCEPTION 'Enter a quantity above zero.'; END IF;
    IF coalesce(p_data ->> 'amount_paid', '') !~ c_num THEN RAISE EXCEPTION 'Enter the amount paid (0 if there was none).'; END IF;
    v_date   := (p_data ->> 'event_date')::date;
    v_best   := nullif(p_data ->> 'best_by_date', '')::date;
    v_qty    := (p_data ->> 'quantity')::numeric;
    v_amount := round((p_data ->> 'amount_paid')::numeric, 2);

    SELECT * INTO d FROM whatsfresh.tf_copack_delivery(p_account_id, p_batch_id);
    IF NOT FOUND THEN RAISE EXCEPTION 'This delivery is no longer here. Refresh the page.'; END IF;
    IF d.problem IS NOT NULL THEN
      RAISE EXCEPTION 'This delivery cannot be corrected here. % Use Ingredient Batches and Product Batches.', d.problem;
    END IF;

    SELECT l.id INTO v_supplier FROM whatsfresh.locations l
     WHERE l.id = CASE WHEN p_data ->> 'location_id' ~ '^[0-9]{1,9}$' THEN (p_data ->> 'location_id')::integer END
       AND l.account_id IN (p_account_id, 0) AND (l.deleted_at IS NULL OR l.id = d.location_id);
    IF NOT FOUND THEN RAISE EXCEPTION 'Pick the supplier.'; END IF;
    SELECT m.id INTO v_measure FROM whatsfresh.measures m
     WHERE m.id = CASE WHEN p_data ->> 'measure_id' ~ '^[0-9]{1,9}$' THEN (p_data ->> 'measure_id')::integer END
       AND m.account_id IN (p_account_id, 0) AND (m.deleted_at IS NULL OR m.id = d.measure_id);
    IF NOT FOUND THEN RAISE EXCEPTION 'Pick the measure.'; END IF;

    -- Once our batch has shipped its number is on paper elsewhere. The number on the case can still be corrected.
    v_same_qty := d.our_total IS NULL OR (d.our_total = d.total AND d.our_measure_id IS NOT DISTINCT FROM d.measure_id);
    IF d.ship_count > 0 THEN
      IF upper(v_ours) <> upper(btrim(d.our_number)) THEN
        RAISE EXCEPTION 'Our batch % has already shipped, so its number stays. Only the number on the case can be corrected.', d.our_number;
      ELSIF v_same_qty AND v_measure IS DISTINCT FROM d.our_measure_id THEN
        RAISE EXCEPTION 'Our batch % has already shipped, so its measure stays.', d.our_number;
      ELSIF v_same_qty AND v_qty < d.ship_total THEN
        RAISE EXCEPTION '% of our batch % already shipped. The quantity cannot be less than that.', trim_scale(d.ship_total), d.our_number;
      END IF;
    END IF;

    -- A changed number must be free, on each side.
    IF upper(v_number) <> upper(btrim(d.batch_number)) THEN
      SELECT b.batch_number, b.event_date, e.name INTO v_other FROM whatsfresh.batches b JOIN whatsfresh.entities e ON e.id = b.entity_id
       WHERE b.account_id = p_account_id AND b.entity_kind = 'Shop' AND b.deleted_at IS NULL AND b.id <> d.id AND upper(btrim(b.batch_number)) = upper(v_number) LIMIT 1;
      IF FOUND THEN
        RAISE EXCEPTION 'Batch number % is already recorded for % (received %). Check the label: the number must be exactly as printed.',
          v_other.batch_number, v_other.name, coalesce(v_other.event_date::text, 'no date');
      END IF;
    END IF;
    IF upper(v_ours) <> upper(btrim(d.our_number)) THEN
      SELECT b.batch_number, b.event_date, e.name INTO v_other FROM whatsfresh.batches b JOIN whatsfresh.entities e ON e.id = b.entity_id
       WHERE b.account_id = p_account_id AND b.entity_kind = 'Prod' AND b.deleted_at IS NULL AND b.id <> d.our_id AND upper(btrim(b.batch_number)) = upper(v_ours) LIMIT 1;
      IF FOUND THEN
        RAISE EXCEPTION 'Our batch number % is already used by % (batch date %). Enter a different number.',
          v_other.batch_number, v_other.name, coalesce(v_other.event_date::text, 'none');
      END IF;
    END IF;

    SELECT * INTO v_shop FROM whatsfresh.batches WHERE id = d.id FOR UPDATE;
    v_new_qty := v_shop.quantity;
    v_price   := v_shop.unit_price;
    IF v_qty <> d.total OR v_amount <> d.amount THEN
      -- The delivery may count in packages (10 cases of 12): keep that count, and a price that gives the amount back.
      IF v_qty <> d.total THEN v_new_qty := round(v_qty / coalesce(nullif(v_shop.unit_quantity, 0), 1), 6); END IF;
      FOR i IN 2..10 LOOP
        v_price := round(v_amount / v_new_qty, i);
        EXIT WHEN round(v_price * v_new_qty, 2) = v_amount;
      END LOOP;
    END IF;
    UPDATE whatsfresh.batches
       SET batch_number = v_number, quantity = trim_scale(v_new_qty), unit_price = v_price, measure_id = v_measure,
           event_date = v_date, best_by_date = v_best, location_id = v_supplier, updated_at = now(), updated_by = p_user
     WHERE id = d.id;

    UPDATE whatsfresh.batches
       SET batch_number = v_ours,
           quantity     = CASE WHEN v_same_qty THEN v_qty ELSE quantity END,
           measure_id   = CASE WHEN v_same_qty THEN v_measure ELSE measure_id END,
           event_date   = CASE WHEN d.our_date IS NULL OR d.our_date = d.event_date THEN v_date ELSE event_date END,
           best_by_date = CASE WHEN d.our_best_by IS NULL OR d.our_best_by = d.best_by_date THEN v_best ELSE best_by_date END,
           location_id  = CASE WHEN d.our_location_id IS NULL OR d.our_location_id = d.location_id THEN v_supplier ELSE location_id END,
           updated_at = now(), updated_by = p_user
     WHERE id = d.our_id;

    RETURN jsonb_build_object('success', true, 'mode', 'update',
      'data', jsonb_build_object('id', d.id, 'batch_number', v_number, 'product_batch_id', d.our_id, 'product_batch_number', v_ours));
  EXCEPTION
    WHEN raise_exception THEN
      RETURN jsonb_build_object('success', false, 'error', SQLERRM);
    WHEN unique_violation THEN
      RETURN jsonb_build_object('success', false, 'error', 'That number belongs to a batch of the same item that was removed earlier. Check the number, or restore that batch on Ingredient Batches or Product Batches.');
    WHEN OTHERS THEN
      RAISE WARNING 'f_copack_correct: % %', SQLSTATE, SQLERRM;
      RETURN jsonb_build_object('success', false, 'error', 'This correction could not be saved, and nothing was changed. Check the entries and try again.');
  END;
END
$function$
;

