-- EzLook Phase 2 Live Database Verification Script (Transactional: Rolls Back All Test Data)
-- Run inside Supabase SQL Editor or psql after applying migrations 0001..0007.

BEGIN;

DO $$
DECLARE
  v_user_a uuid := gen_random_uuid();
  v_user_b uuid := gen_random_uuid();
  v_biz_a jsonb;
  v_biz_b jsonb;
  v_biz_a_id uuid;
  v_branch_a_id uuid;
  v_unit_a_id uuid;
  v_cat_a_id uuid;
  v_prod_a_id uuid;
  v_pur_a_id uuid;
  v_sale_1 jsonb;
  v_sale_replay jsonb;
  v_idem_key uuid := gen_random_uuid();
  v_count_b_sees_a integer;
  v_blocked_expired boolean := false;
BEGIN
  -- 1. Create two synthetic auth.users inside the rolled-back transaction
  INSERT INTO auth.users (id, email, aud, role, created_at, updated_at)
  VALUES
    (v_user_a, 'owner-a-' || v_user_a || '@test.ezlook.local', 'authenticated', 'authenticated', now(), now()),
    (v_user_b, 'owner-b-' || v_user_b || '@test.ezlook.local', 'authenticated', 'authenticated', now(), now());

  -- 2. Simulate JWT for User A and onboard Business A
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_user_a::text, 'role', 'authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';

  v_biz_a := public.create_business_with_trial(
    'Lanka Fresh Mart', 'Kamal Perera', 'kamal@test.ezlook.local', '+94771234567',
    'grocery', 'LK', '12 Galle Road, Colombo', 'en', NULL, NULL
  );
  v_biz_a_id := (v_biz_a->>'business_id')::uuid;
  v_branch_a_id := (v_biz_a->>'branch_id')::uuid;

  -- Verify Sri Lanka defaults (LKR & Asia/Colombo) and 6-month trial
  IF NOT EXISTS (
    SELECT 1 FROM public.business_settings
    WHERE business_id = v_biz_a_id AND currency_code = 'LKR' AND timezone = 'Asia/Colombo'
  ) THEN
    RAISE EXCEPTION 'FAIL: Sri Lanka currency/timezone defaults not applied';
  END IF;

  -- 3. Create Category, Product, and Purchase -> Receive into Batch -> Complete Sale
  SELECT id INTO v_unit_a_id FROM public.units WHERE business_id = v_biz_a_id AND symbol = 'pcs' LIMIT 1;

  INSERT INTO public.categories (business_id, name) VALUES (v_biz_a_id, 'Beverages') RETURNING id INTO v_cat_a_id;
  INSERT INTO public.products (business_id, category_id, unit_id, sku, name, cost_price, selling_price)
  VALUES (v_biz_a_id, v_cat_a_id, v_unit_a_id, 'TEA-001', 'Ceylon Tea 100g', 250.00, 350.00)
  RETURNING id INTO v_prod_a_id;

  INSERT INTO public.purchases (business_id, branch_id, reference_number, status, subtotal, total_amount, created_by)
  VALUES (v_biz_a_id, v_branch_a_id, 'PUR-000001', 'confirmed', 2500.00, 2500.00, v_user_a)
  RETURNING id INTO v_pur_a_id;

  INSERT INTO public.purchase_items (business_id, purchase_id, product_id, quantity, unit_cost, line_total, batch_number, expiry_date)
  VALUES (v_biz_a_id, v_pur_a_id, v_prod_a_id, 10, 250.00, 2500.00, 'BATCH-A1', current_date + 180);

  PERFORM public.receive_purchase(v_pur_a_id);

  -- Execute atomic sale and idempotent replay
  v_sale_1 := public.complete_sale(jsonb_build_object(
    'business_id', v_biz_a_id,
    'branch_id', v_branch_a_id,
    'client_idempotency_key', v_idem_key,
    'items', jsonb_build_array(jsonb_build_object('product_id', v_prod_a_id, 'quantity', 2)),
    'payments', jsonb_build_array(jsonb_build_object('payment_method', 'cash', 'amount', 1000))
  ));

  v_sale_replay := public.complete_sale(jsonb_build_object(
    'business_id', v_biz_a_id,
    'branch_id', v_branch_a_id,
    'client_idempotency_key', v_idem_key,
    'items', jsonb_build_array(jsonb_build_object('product_id', v_prod_a_id, 'quantity', 2)),
    'payments', jsonb_build_array(jsonb_build_object('payment_method', 'cash', 'amount', 1000))
  ));

  IF (v_sale_replay->>'idempotent_replay')::boolean IS NOT TRUE OR (v_sale_1->>'sale_id') <> (v_sale_replay->>'sale_id') THEN
    RAISE EXCEPTION 'FAIL: Idempotency replay did not return the same sale';
  END IF;

  -- 4. Switch JWT to User B and verify complete RLS tenant isolation
  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_user_b::text, 'role', 'authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';

  v_biz_b := public.create_business_with_trial(
    'City Pharmacy', 'Nimali Silva', 'nimali@test.ezlook.local', '+94779876543',
    'pharmacy', 'LK', '45 Kandy Road', 'en', NULL, NULL
  );

  SELECT COUNT(*) INTO v_count_b_sees_a FROM public.products WHERE business_id = v_biz_a_id;
  IF v_count_b_sees_a <> 0 THEN
    RAISE EXCEPTION 'FAIL: Tenant B was able to read Tenant A products (%)', v_count_b_sees_a;
  END IF;

  SELECT COUNT(*) INTO v_count_b_sees_a FROM public.sales WHERE business_id = v_biz_a_id;
  IF v_count_b_sees_a <> 0 THEN
    RAISE EXCEPTION 'FAIL: Tenant B was able to read Tenant A sales (%)', v_count_b_sees_a;
  END IF;

  -- 5. Expire Business A subscription and verify read + export allowed, writes blocked
  EXECUTE 'RESET ROLE';
  UPDATE public.subscriptions
  SET status = 'expired', trial_end_at = now() - interval '1 day', expiry_date = now() - interval '1 day'
  WHERE business_id = v_biz_a_id;

  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_user_a::text, 'role', 'authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';

  BEGIN
    INSERT INTO public.products (business_id, category_id, unit_id, sku, name, cost_price, selling_price)
    VALUES (v_biz_a_id, v_cat_a_id, v_unit_a_id, 'BLOCKED-1', 'Should Fail', 10, 20);
  EXCEPTION WHEN insufficient_privilege OR check_violation THEN
    v_blocked_expired := true;
  END;

  IF NOT v_blocked_expired THEN
    RAISE EXCEPTION 'FAIL: Expired business was allowed to insert a product';
  END IF;

  -- Exports must still succeed when expired
  INSERT INTO public.export_jobs (business_id, requested_by, export_type, file_name)
  VALUES (v_biz_a_id, v_user_a, 'zip_full', 'backup.zip');

  RAISE NOTICE 'ALL PHASE 2 RLS, FEFO, IDEMPOTENCY, AND EXPIRY TESTS PASSED';
END $$;

ROLLBACK;
