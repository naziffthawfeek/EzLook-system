-- EzLook Migration 0006: Authoritative Transactional RPC Functions

-- 1. Business Onboarding & 6-Month Trial Creation (Backend-Enforced)
CREATE OR REPLACE FUNCTION public.create_business_with_trial(
  p_business_name text,
  p_owner_name text,
  p_email text,
  p_phone text,
  p_business_type public.business_type,
  p_country_code text,
  p_address text,
  p_language public.supported_language DEFAULT 'en',
  p_currency_code text DEFAULT NULL,
  p_timezone text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_country text := upper(trim(COALESCE(p_country_code, 'LK')));
  v_currency text;
  v_timezone text;
  v_plan public.subscription_plans%ROWTYPE;
  v_business_id uuid;
  v_branch_id uuid;
  v_subscription_id uuid;
  v_now timestamptz := timezone('utc', now());
  v_trial_end timestamptz;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required';
  END IF;

  -- V1 rule: One business account per registered owner account
  IF EXISTS (
    SELECT 1 FROM public.business_members bm
    WHERE bm.user_id = v_user_id AND bm.role = 'owner'
  ) THEN
    RAISE EXCEPTION 'OWNER_ALREADY_HAS_BUSINESS: V1 allows one business per owner account';
  END IF;

  IF char_length(trim(COALESCE(p_business_name, ''))) < 2 THEN
    RAISE EXCEPTION 'VALIDATION_ERROR: Business name is required';
  END IF;

  IF char_length(trim(COALESCE(p_owner_name, ''))) < 2 THEN
    RAISE EXCEPTION 'VALIDATION_ERROR: Owner name is required';
  END IF;

  v_currency := COALESCE(
    NULLIF(upper(trim(p_currency_code)), ''),
    CASE WHEN v_country = 'LK' THEN 'LKR' ELSE 'USD' END
  );

  v_timezone := COALESCE(
    NULLIF(trim(p_timezone), ''),
    CASE WHEN v_country = 'LK' THEN 'Asia/Colombo' ELSE 'UTC' END
  );

  SELECT * INTO v_plan
  FROM public.subscription_plans
  WHERE code = 'standard_monthly' AND is_active = true
  LIMIT 1;

  IF v_plan.id IS NULL THEN
    RAISE EXCEPTION 'CONFIGURATION_ERROR: Standard subscription plan is missing';
  END IF;

  v_trial_end := v_now + make_interval(months => v_plan.trial_months);

  INSERT INTO public.user_profiles (id, full_name, email, phone, preferred_language)
  VALUES (v_user_id, trim(p_owner_name), trim(p_email), NULLIF(trim(p_phone), ''), p_language)
  ON CONFLICT (id) DO UPDATE SET
    full_name = EXCLUDED.full_name,
    email = EXCLUDED.email,
    phone = EXCLUDED.phone,
    preferred_language = EXCLUDED.preferred_language;

  INSERT INTO public.businesses (
    owner_user_id, name, business_type, country_code, email, phone, address
  )
  VALUES (
    v_user_id, trim(p_business_name), p_business_type, v_country, trim(p_email), trim(p_phone), COALESCE(trim(p_address), '')
  )
  RETURNING id INTO v_business_id;

  INSERT INTO public.branches (business_id, name, code, address, phone, is_default)
  VALUES (v_business_id, 'Main Branch', 'MAIN', COALESCE(trim(p_address), ''), NULLIF(trim(p_phone), ''), true)
  RETURNING id INTO v_branch_id;

  INSERT INTO public.business_members (business_id, user_id, branch_id, role, status)
  VALUES (v_business_id, v_user_id, v_branch_id, 'owner', 'active');

  INSERT INTO public.business_settings (business_id, currency_code, timezone, language)
  VALUES (v_business_id, v_currency, v_timezone, p_language);

  INSERT INTO public.invoice_sequences (business_id)
  VALUES (v_business_id);

  -- Seed practical measurement units for the new business
  INSERT INTO public.units (business_id, name, symbol, allow_decimal)
  VALUES
    (v_business_id, 'Pieces', 'pcs', false),
    (v_business_id, 'Kilogram', 'kg', true),
    (v_business_id, 'Gram', 'g', true),
    (v_business_id, 'Liter', 'L', true),
    (v_business_id, 'Milliliter', 'ml', true),
    (v_business_id, 'Box', 'box', false),
    (v_business_id, 'Pack', 'pack', false);

  -- Seed default expense categories
  INSERT INTO public.expense_categories (business_id, name)
  VALUES
    (v_business_id, 'Rent & Utilities'),
    (v_business_id, 'Transport & Delivery'),
    (v_business_id, 'Packaging & Supplies'),
    (v_business_id, 'Maintenance'),
    (v_business_id, 'Miscellaneous');

  INSERT INTO public.subscriptions (
    business_id, plan_id, status, payment_status,
    trial_start_at, trial_end_at, expiry_date
  )
  VALUES (
    v_business_id, v_plan.id, 'trialing', 'none',
    v_now, v_trial_end, v_trial_end
  )
  RETURNING id INTO v_subscription_id;

  -- Separate premium entitlements (disabled by default in Standard V1)
  INSERT INTO public.feature_entitlements (business_id, subscription_id, feature_key, is_enabled, source)
  VALUES
    (v_business_id, v_subscription_id, 'employee_management', false, 'standard_plan'),
    (v_business_id, v_subscription_id, 'multi_branch', false, 'standard_plan'),
    (v_business_id, v_subscription_id, 'advanced_barcode', false, 'standard_plan'),
    (v_business_id, v_subscription_id, 'advanced_hardware_printing', false, 'standard_plan');

  INSERT INTO public.subscription_events (
    business_id, subscription_id, event_type, dedupe_key, payload
  )
  VALUES (
    v_business_id,
    v_subscription_id,
    'trial_started',
    'trial_started',
    jsonb_build_object('trial_start_at', v_now, 'trial_end_at', v_trial_end, 'trial_months', v_plan.trial_months)
  );

  INSERT INTO public.audit_logs (
    business_id, actor_user_id, action, entity_type, entity_id, new_values
  )
  VALUES (
    v_business_id, v_user_id, 'business_onboarded', 'businesses', v_business_id,
    jsonb_build_object('business_name', trim(p_business_name), 'country_code', v_country, 'currency_code', v_currency, 'timezone', v_timezone)
  );

  RETURN jsonb_build_object(
    'business_id', v_business_id,
    'branch_id', v_branch_id,
    'subscription_id', v_subscription_id,
    'trial_end_at', v_trial_end
  );
END;
$$;

-- 2. Receive Purchase into Batches & Stock Ledger (Atomic)
CREATE OR REPLACE FUNCTION public.receive_purchase(p_purchase_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_purchase public.purchases%ROWTYPE;
  v_item RECORD;
  v_batch_id uuid;
  v_now timestamptz := timezone('utc', now());
  v_batches_created integer := 0;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required';
  END IF;

  SELECT * INTO v_purchase
  FROM public.purchases
  WHERE id = p_purchase_id
  FOR UPDATE;

  IF v_purchase.id IS NULL THEN
    RAISE EXCEPTION 'NOT_FOUND: Purchase not found';
  END IF;

  IF NOT public.is_business_member(v_purchase.business_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Access denied';
  END IF;

  IF NOT public.is_business_writable(v_purchase.business_id) THEN
    RAISE EXCEPTION 'SUBSCRIPTION_EXPIRED: Active trial or subscription required';
  END IF;

  IF v_purchase.status NOT IN ('draft', 'confirmed') THEN
    RAISE EXCEPTION 'INVALID_STATE: Purchase is already %', v_purchase.status;
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.purchase_items WHERE purchase_id = p_purchase_id) THEN
    RAISE EXCEPTION 'VALIDATION_ERROR: Purchase must have at least one item before receiving';
  END IF;

  FOR v_item IN
    SELECT pi.*
    FROM public.purchase_items pi
    WHERE pi.purchase_id = p_purchase_id
    ORDER BY pi.product_id, pi.id
  LOOP
    INSERT INTO public.stock_batches (
      business_id, branch_id, product_id, supplier_id, purchase_item_id,
      batch_number, manufactured_date, expiry_date,
      unit_cost, selling_price, quantity_received, quantity_remaining, received_at
    )
    VALUES (
      v_purchase.business_id,
      v_purchase.branch_id,
      v_item.product_id,
      v_purchase.supplier_id,
      v_item.id,
      COALESCE(NULLIF(trim(v_item.batch_number), ''), 'PUR-' || left(v_purchase.id::text, 8)),
      v_item.manufactured_date,
      v_item.expiry_date,
      v_item.unit_cost,
      v_item.selling_price,
      v_item.quantity,
      v_item.quantity,
      v_now
    )
    RETURNING id INTO v_batch_id;

    INSERT INTO public.stock_movements (
      business_id, branch_id, product_id, batch_id,
      movement_type, quantity_delta, unit_cost,
      reference_type, reference_id, reason, created_by
    )
    VALUES (
      v_purchase.business_id,
      v_purchase.branch_id,
      v_item.product_id,
      v_batch_id,
      'purchase_receive',
      v_item.quantity,
      v_item.unit_cost,
      'purchases',
      v_purchase.id,
      'Purchase received: ' || v_purchase.reference_number,
      v_user_id
    );

    INSERT INTO public.inventory_balances (business_id, branch_id, product_id, quantity_on_hand, updated_at)
    VALUES (v_purchase.business_id, v_purchase.branch_id, v_item.product_id, v_item.quantity, v_now)
    ON CONFLICT (business_id, branch_id, product_id)
    DO UPDATE SET
      quantity_on_hand = public.inventory_balances.quantity_on_hand + EXCLUDED.quantity_on_hand,
      updated_at = v_now;

    v_batches_created := v_batches_created + 1;
  END LOOP;

  UPDATE public.purchases
  SET status = 'received', received_at = v_now
  WHERE id = p_purchase_id;

  INSERT INTO public.audit_logs (
    business_id, actor_user_id, action, entity_type, entity_id, new_values
  )
  VALUES (
    v_purchase.business_id, v_user_id, 'purchase_received', 'purchases', v_purchase.id,
    jsonb_build_object('batches_created', v_batches_created, 'reference_number', v_purchase.reference_number)
  );

  RETURN jsonb_build_object(
    'purchase_id', v_purchase.id,
    'status', 'received',
    'batches_created', v_batches_created
  );
END;
$$;

-- 3. Manual Stock Adjustment (Requires mandatory reason; prevents negative stock)
CREATE OR REPLACE FUNCTION public.adjust_stock(
  p_business_id uuid,
  p_branch_id uuid,
  p_product_id uuid,
  p_batch_id uuid,
  p_adjustment_type text,
  p_quantity numeric,
  p_reason text,
  p_notes text DEFAULT ''
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_batch public.stock_batches%ROWTYPE;
  v_delta numeric(14, 4);
  v_adjustment_id uuid;
  v_now timestamptz := timezone('utc', now());
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required';
  END IF;

  IF NOT public.is_business_member(p_business_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Access denied';
  END IF;

  IF NOT public.is_business_writable(p_business_id) THEN
    RAISE EXCEPTION 'SUBSCRIPTION_EXPIRED: Active trial or subscription required';
  END IF;

  IF p_adjustment_type NOT IN ('increase', 'decrease') THEN
    RAISE EXCEPTION 'VALIDATION_ERROR: adjustment_type must be increase or decrease';
  END IF;

  IF p_quantity IS NULL OR p_quantity <= 0 THEN
    RAISE EXCEPTION 'VALIDATION_ERROR: Quantity must be greater than zero';
  END IF;

  IF char_length(trim(COALESCE(p_reason, ''))) < 3 THEN
    RAISE EXCEPTION 'VALIDATION_ERROR: Adjustment reason is required';
  END IF;

  SELECT * INTO v_batch
  FROM public.stock_batches
  WHERE id = p_batch_id
    AND business_id = p_business_id
    AND branch_id = p_branch_id
    AND product_id = p_product_id
  FOR UPDATE;

  IF v_batch.id IS NULL THEN
    RAISE EXCEPTION 'NOT_FOUND: Stock batch not found';
  END IF;

  IF p_adjustment_type = 'decrease' THEN
    IF v_batch.quantity_remaining < p_quantity THEN
      RAISE EXCEPTION 'INSUFFICIENT_STOCK: Batch only has % remaining', v_batch.quantity_remaining;
    END IF;
    v_delta := -p_quantity;
  ELSE
    IF (v_batch.quantity_remaining + p_quantity) > v_batch.quantity_received THEN
      -- Expand quantity_received when increasing beyond initial receipt via adjustment
      UPDATE public.stock_batches
      SET quantity_received = quantity_remaining + p_quantity
      WHERE id = v_batch.id;
    END IF;
    v_delta := p_quantity;
  END IF;

  UPDATE public.stock_batches
  SET quantity_remaining = quantity_remaining + v_delta
  WHERE id = v_batch.id;

  INSERT INTO public.stock_adjustments (
    business_id, branch_id, product_id, batch_id,
    adjustment_type, quantity, reason, notes, created_by
  )
  VALUES (
    p_business_id, p_branch_id, p_product_id, p_batch_id,
    p_adjustment_type, p_quantity, trim(p_reason), COALESCE(trim(p_notes), ''), v_user_id
  )
  RETURNING id INTO v_adjustment_id;

  INSERT INTO public.stock_movements (
    business_id, branch_id, product_id, batch_id,
    movement_type, quantity_delta, unit_cost,
    reference_type, reference_id, reason, created_by
  )
  VALUES (
    p_business_id, p_branch_id, p_product_id, p_batch_id,
    CASE WHEN p_adjustment_type = 'increase' THEN 'adjustment_in'::public.stock_movement_type ELSE 'adjustment_out'::public.stock_movement_type END,
    v_delta, v_batch.unit_cost,
    'stock_adjustments', v_adjustment_id, trim(p_reason), v_user_id
  );

  INSERT INTO public.inventory_balances (business_id, branch_id, product_id, quantity_on_hand, updated_at)
  VALUES (p_business_id, p_branch_id, p_product_id, GREATEST(v_delta, 0), v_now)
  ON CONFLICT (business_id, branch_id, product_id)
  DO UPDATE SET
    quantity_on_hand = public.inventory_balances.quantity_on_hand + v_delta,
    updated_at = v_now;

  INSERT INTO public.audit_logs (
    business_id, actor_user_id, action, entity_type, entity_id, new_values
  )
  VALUES (
    p_business_id, v_user_id, 'stock_adjusted', 'stock_adjustments', v_adjustment_id,
    jsonb_build_object('product_id', p_product_id, 'batch_id', p_batch_id, 'type', p_adjustment_type, 'quantity', p_quantity, 'reason', trim(p_reason))
  );

  RETURN jsonb_build_object('adjustment_id', v_adjustment_id, 'delta', v_delta);
END;
$$;

-- 4. Atomic POS Checkout with FEFO Batch Allocation, Idempotency & Concurrency Locking
CREATE OR REPLACE FUNCTION public.complete_sale(p_payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_business_id uuid := (p_payload->>'business_id')::uuid;
  v_branch_id uuid := (p_payload->>'branch_id')::uuid;
  v_customer_id uuid := NULLIF(p_payload->>'customer_id', '')::uuid;
  v_idempotency_key uuid := (p_payload->>'client_idempotency_key')::uuid;
  v_inv_disc_type public.discount_type := COALESCE((p_payload->>'invoice_discount_type')::public.discount_type, 'none');
  v_inv_disc_val numeric(14, 4) := COALESCE((p_payload->>'invoice_discount_value')::numeric, 0);
  v_notes text := COALESCE(p_payload->>'notes', '');

  v_existing_sale public.sales%ROWTYPE;
  v_existing_invoice public.invoices%ROWTYPE;
  v_business public.businesses%ROWTYPE;
  v_settings public.business_settings%ROWTYPE;
  v_customer public.customers%ROWTYPE;
  v_business_local_date date;

  v_sale_id uuid;
  v_invoice_id uuid;
  v_seq public.invoice_sequences%ROWTYPE;
  v_sale_number text;
  v_invoice_number text;
  v_now timestamptz := timezone('utc', now());

  v_line jsonb;
  v_product RECORD;
  v_batch RECORD;
  v_req_qty numeric(14, 4);
  v_rem_qty numeric(14, 4);
  v_take_qty numeric(14, 4);
  v_avail_qty numeric(14, 4);

  v_item_disc_type public.discount_type;
  v_item_disc_val numeric(14, 4);
  v_slice_gross numeric(14, 2);
  v_slice_disc numeric(14, 2);
  v_slice_after_disc numeric(14, 2);
  v_eff_tax_rate numeric(6, 4);
  v_slice_tax numeric(14, 2);

  v_gross_subtotal numeric(14, 2) := 0;
  v_item_discount_total numeric(14, 2) := 0;
  v_after_item_disc_total numeric(14, 2) := 0;
  v_invoice_discount_amount numeric(14, 2) := 0;
  v_tax_total numeric(14, 2) := 0;
  v_net_total numeric(14, 2) := 0;
  v_cogs_total numeric(14, 2) := 0;
  v_amount_paid numeric(14, 2) := 0;
  v_change_amount numeric(14, 2) := 0;
  v_pay jsonb;
  v_sale_item_id uuid;
  v_inv_disc_ratio numeric(18, 10) := 1;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required';
  END IF;

  IF v_business_id IS NULL OR v_branch_id IS NULL OR v_idempotency_key IS NULL THEN
    RAISE EXCEPTION 'VALIDATION_ERROR: business_id, branch_id, and client_idempotency_key are required';
  END IF;

  IF NOT public.is_business_member(v_business_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Access denied';
  END IF;

  -- Idempotency check BEFORE write lock so retries work cleanly
  SELECT * INTO v_existing_sale
  FROM public.sales
  WHERE business_id = v_business_id AND client_idempotency_key = v_idempotency_key;

  IF v_existing_sale.id IS NOT NULL THEN
    SELECT * INTO v_existing_invoice FROM public.invoices WHERE sale_id = v_existing_sale.id;
    RETURN jsonb_build_object(
      'sale_id', v_existing_sale.id,
      'invoice_id', v_existing_invoice.id,
      'sale_number', v_existing_sale.sale_number,
      'invoice_number', v_existing_invoice.invoice_number,
      'net_total', v_existing_sale.net_total,
      'change_amount', v_existing_sale.change_amount,
      'idempotent_replay', true
    );
  END IF;

  IF NOT public.is_business_writable(v_business_id) THEN
    RAISE EXCEPTION 'SUBSCRIPTION_EXPIRED: Active trial or subscription required';
  END IF;

  IF jsonb_typeof(p_payload->'items') <> 'array' OR jsonb_array_length(p_payload->'items') = 0 THEN
    RAISE EXCEPTION 'VALIDATION_ERROR: At least one cart item is required';
  END IF;

  IF jsonb_typeof(p_payload->'payments') <> 'array' OR jsonb_array_length(p_payload->'payments') = 0 THEN
    RAISE EXCEPTION 'VALIDATION_ERROR: At least one payment is required';
  END IF;

  SELECT * INTO v_business FROM public.businesses WHERE id = v_business_id;
  SELECT * INTO v_settings FROM public.business_settings WHERE business_id = v_business_id;
  v_business_local_date := (v_now AT TIME ZONE v_settings.timezone)::date;

  IF v_customer_id IS NOT NULL THEN
    SELECT * INTO v_customer FROM public.customers WHERE id = v_customer_id AND business_id = v_business_id;
    IF v_customer.id IS NULL THEN
      RAISE EXCEPTION 'NOT_FOUND: Customer not found in business';
    END IF;
  END IF;

  -- Lock inventory_balances deterministically by product_id to prevent deadlocks
  PERFORM 1
  FROM public.inventory_balances ib
  WHERE ib.business_id = v_business_id
    AND ib.branch_id = v_branch_id
    AND ib.product_id IN (
      SELECT DISTINCT (item->>'product_id')::uuid
      FROM jsonb_array_elements(p_payload->'items') AS item
    )
  ORDER BY ib.product_id
  FOR UPDATE;

  -- Increment sequence numbers under lock
  SELECT * INTO v_seq
  FROM public.invoice_sequences
  WHERE business_id = v_business_id
  FOR UPDATE;

  v_sale_number := v_settings.sale_prefix || '-' || lpad((v_seq.last_sale_number + 1)::text, 6, '0');
  v_invoice_number := v_settings.invoice_prefix || '-' || lpad((v_seq.last_invoice_number + 1)::text, 6, '0');

  UPDATE public.invoice_sequences
  SET
    last_sale_number = last_sale_number + 1,
    last_invoice_number = last_invoice_number + 1,
    updated_at = v_now
  WHERE business_id = v_business_id;

  -- Insert provisional sale header (updated with exact computed totals below)
  INSERT INTO public.sales (
    business_id, branch_id, customer_id, client_idempotency_key,
    sale_number, status, gross_subtotal, item_discount_total,
    invoice_discount_type, invoice_discount_value, invoice_discount_amount,
    tax_mode_snapshot, tax_total, net_total, cogs_total,
    amount_paid, change_amount, notes, sold_at, created_by
  )
  VALUES (
    v_business_id, v_branch_id, v_customer_id, v_idempotency_key,
    v_sale_number, 'completed', 0, 0,
    v_inv_disc_type, v_inv_disc_val, 0,
    CASE WHEN v_settings.tax_enabled THEN v_settings.tax_mode ELSE 'none'::public.tax_mode END,
    0, 0, 0, 0, 0, v_notes, v_now, v_user_id
  )
  RETURNING id INTO v_sale_id;

  -- Process each cart line with FEFO batch allocation
  FOR v_line IN SELECT * FROM jsonb_array_elements(p_payload->'items')
  LOOP
    SELECT p.*, u.symbol AS unit_symbol, u.allow_decimal
    INTO v_product
    FROM public.products p
    JOIN public.units u ON u.id = p.unit_id
    WHERE p.id = (v_line->>'product_id')::uuid
      AND p.business_id = v_business_id;

    IF v_product.id IS NULL THEN
      RAISE EXCEPTION 'NOT_FOUND: Product not found';
    END IF;

    IF v_product.status <> 'active' THEN
      RAISE EXCEPTION 'VALIDATION_ERROR: Product % is archived', v_product.name;
    END IF;

    v_req_qty := (v_line->>'quantity')::numeric;
    IF v_req_qty IS NULL OR v_req_qty <= 0 THEN
      RAISE EXCEPTION 'VALIDATION_ERROR: Invalid quantity for %', v_product.name;
    END IF;

    IF NOT v_product.allow_decimal AND v_req_qty <> trunc(v_req_qty) THEN
      RAISE EXCEPTION 'VALIDATION_ERROR: Fractional quantity not allowed for %', v_product.name;
    END IF;

    SELECT COALESCE(SUM(sb.quantity_remaining), 0) INTO v_avail_qty
    FROM public.stock_batches sb
    WHERE sb.business_id = v_business_id
      AND sb.branch_id = v_branch_id
      AND sb.product_id = v_product.id
      AND sb.quantity_remaining > 0
      AND (v_settings.allow_expired_sale OR sb.expiry_date IS NULL OR sb.expiry_date >= v_business_local_date);

    IF v_avail_qty < v_req_qty THEN
      RAISE EXCEPTION 'INSUFFICIENT_STOCK: Available % for % is %, requested %', v_product.unit_symbol, v_product.name, v_avail_qty, v_req_qty;
    END IF;

    -- Determine non-stacking item discount
    IF v_line ? 'item_discount_type' AND (v_line->>'item_discount_type') IS NOT NULL THEN
      v_item_disc_type := (v_line->>'item_discount_type')::public.discount_type;
      v_item_disc_val := COALESCE((v_line->>'item_discount_value')::numeric, 0);
    ELSE
      v_item_disc_type := v_product.default_discount_type;
      v_item_disc_val := v_product.default_discount_value;
    END IF;

    IF v_item_disc_val < 0 THEN
      RAISE EXCEPTION 'VALIDATION_ERROR: Discount cannot be negative';
    END IF;
    IF v_item_disc_type = 'percentage' AND v_item_disc_val > 100 THEN
      RAISE EXCEPTION 'VALIDATION_ERROR: Percentage discount cannot exceed 100%%';
    END IF;

    v_eff_tax_rate := CASE
      WHEN v_settings.tax_enabled AND v_settings.tax_mode <> 'none' AND NOT v_product.is_tax_exempt
        THEN COALESCE(v_product.tax_rate, v_settings.default_tax_rate)
      ELSE 0
    END;

    v_rem_qty := v_req_qty;

    FOR v_batch IN
      SELECT *
      FROM public.stock_batches sb
      WHERE sb.business_id = v_business_id
        AND sb.branch_id = v_branch_id
        AND sb.product_id = v_product.id
        AND sb.quantity_remaining > 0
        AND (v_settings.allow_expired_sale OR sb.expiry_date IS NULL OR sb.expiry_date >= v_business_local_date)
      ORDER BY sb.expiry_date ASC NULLS LAST, sb.received_at ASC, sb.created_at ASC
      FOR UPDATE
    LOOP
      EXIT WHEN v_rem_qty <= 0;

      v_take_qty := LEAST(v_rem_qty, v_batch.quantity_remaining);
      v_slice_gross := ROUND(COALESCE(v_batch.selling_price, v_product.selling_price) * v_take_qty, 2);

      IF v_item_disc_type = 'percentage' THEN
        v_slice_disc := ROUND(v_slice_gross * (v_item_disc_val / 100), 2);
      ELSIF v_item_disc_type = 'fixed' THEN
        -- Allocate fixed discount proportionally across batch slices so total equals fixed value per unit or line
        v_slice_disc := ROUND(LEAST(v_item_disc_val * (v_take_qty / v_req_qty), v_slice_gross), 2);
      ELSE
        v_slice_disc := 0;
      END IF;

      IF v_slice_disc > v_slice_gross THEN
        RAISE EXCEPTION 'VALIDATION_ERROR: Item discount exceeds line price for %', v_product.name;
      END IF;

      v_slice_after_disc := v_slice_gross - v_slice_disc;

      IF v_eff_tax_rate > 0 AND v_settings.tax_mode = 'inclusive' THEN
        v_slice_tax := ROUND(v_slice_after_disc - (v_slice_after_disc / (1 + (v_eff_tax_rate / 100))), 2);
      ELSIF v_eff_tax_rate > 0 AND v_settings.tax_mode = 'exclusive' THEN
        v_slice_tax := ROUND(v_slice_after_disc * (v_eff_tax_rate / 100), 2);
      ELSE
        v_slice_tax := 0;
      END IF;

      INSERT INTO public.sale_items (
        business_id, sale_id, product_id, batch_id,
        product_name_snapshot, sku_snapshot, unit_snapshot,
        quantity, unit_price_snapshot, unit_cost_snapshot,
        product_discount_type, product_discount_value, product_discount_amount,
        item_discount_type, item_discount_value, item_discount_amount,
        tax_rate_snapshot, line_tax_amount, line_net_total
      )
      VALUES (
        v_business_id, v_sale_id, v_product.id, v_batch.id,
        v_product.name, v_product.sku, v_product.unit_symbol,
        v_take_qty, COALESCE(v_batch.selling_price, v_product.selling_price), v_batch.unit_cost,
        v_product.default_discount_type, v_product.default_discount_value, 0,
        v_item_disc_type, v_item_disc_val, v_slice_disc,
        v_eff_tax_rate, v_slice_tax,
        CASE WHEN v_settings.tax_enabled AND v_settings.tax_mode = 'exclusive' THEN v_slice_after_disc + v_slice_tax ELSE v_slice_after_disc END
      )
      RETURNING id INTO v_sale_item_id;

      IF v_item_disc_type <> 'none' AND v_slice_disc > 0 THEN
        INSERT INTO public.sale_discounts (
          business_id, sale_id, sale_item_id, discount_scope, discount_type, input_value, applied_amount
        )
        VALUES (
          v_business_id, v_sale_id, v_sale_item_id, 'item', v_item_disc_type, v_item_disc_val, v_slice_disc
        );
      END IF;

      UPDATE public.stock_batches
      SET quantity_remaining = quantity_remaining - v_take_qty
      WHERE id = v_batch.id;

      INSERT INTO public.stock_movements (
        business_id, branch_id, product_id, batch_id,
        movement_type, quantity_delta, unit_cost,
        reference_type, reference_id, reason, created_by
      )
      VALUES (
        v_business_id, v_branch_id, v_product.id, v_batch.id,
        'sale_out', -v_take_qty, v_batch.unit_cost,
        'sales', v_sale_id, 'Sale ' || v_sale_number, v_user_id
      );

      UPDATE public.inventory_balances
      SET quantity_on_hand = quantity_on_hand - v_take_qty, updated_at = v_now
      WHERE business_id = v_business_id AND branch_id = v_branch_id AND product_id = v_product.id;

      v_gross_subtotal := v_gross_subtotal + v_slice_gross;
      v_item_discount_total := v_item_discount_total + v_slice_disc;
      v_after_item_disc_total := v_after_item_disc_total + v_slice_after_disc;
      v_tax_total := v_tax_total + v_slice_tax;
      v_cogs_total := v_cogs_total + ROUND(v_batch.unit_cost * v_take_qty, 2);

      v_rem_qty := v_rem_qty - v_take_qty;
    END LOOP;
  END LOOP;

  -- Invoice-level discount (applied once after item discounts)
  IF v_inv_disc_val < 0 THEN
    RAISE EXCEPTION 'VALIDATION_ERROR: Invoice discount cannot be negative';
  END IF;

  IF v_inv_disc_type = 'percentage' THEN
    IF v_inv_disc_val > 100 THEN
      RAISE EXCEPTION 'VALIDATION_ERROR: Invoice percentage discount cannot exceed 100%%';
    END IF;
    v_invoice_discount_amount := ROUND(v_after_item_disc_total * (v_inv_disc_val / 100), 2);
  ELSIF v_inv_disc_type = 'fixed' THEN
    IF v_inv_disc_val > v_after_item_disc_total THEN
      RAISE EXCEPTION 'VALIDATION_ERROR: Fixed invoice discount exceeds subtotal';
    END IF;
    v_invoice_discount_amount := ROUND(v_inv_disc_val, 2);
  ELSE
    v_invoice_discount_amount := 0;
  END IF;

  IF v_invoice_discount_amount > 0 AND v_after_item_disc_total > 0 THEN
    v_inv_disc_ratio := (v_after_item_disc_total - v_invoice_discount_amount) / v_after_item_disc_total;
    v_tax_total := ROUND(v_tax_total * v_inv_disc_ratio, 2);
    INSERT INTO public.sale_discounts (
      business_id, sale_id, sale_item_id, discount_scope, discount_type, input_value, applied_amount
    )
    VALUES (
      v_business_id, v_sale_id, NULL, 'invoice', v_inv_disc_type, v_inv_disc_val, v_invoice_discount_amount
    );
  END IF;

  v_net_total := CASE
    WHEN v_settings.tax_enabled AND v_settings.tax_mode = 'exclusive'
      THEN GREATEST(v_after_item_disc_total - v_invoice_discount_amount + v_tax_total, 0)
    ELSE GREATEST(v_after_item_disc_total - v_invoice_discount_amount, 0)
  END;

  -- Record payments (V1 requires full settlement at checkout)
  FOR v_pay IN SELECT * FROM jsonb_array_elements(p_payload->'payments')
  LOOP
    IF COALESCE((v_pay->>'amount')::numeric, 0) <= 0 THEN
      RAISE EXCEPTION 'VALIDATION_ERROR: Payment amount must be positive';
    END IF;

    INSERT INTO public.sale_payments (
      business_id, sale_id, payment_method, amount, reference, paid_at
    )
    VALUES (
      v_business_id,
      v_sale_id,
      (v_pay->>'payment_method')::public.sale_payment_method,
      ROUND((v_pay->>'amount')::numeric, 2),
      NULLIF(trim(v_pay->>'reference'), ''),
      v_now
    );

    v_amount_paid := v_amount_paid + ROUND((v_pay->>'amount')::numeric, 2);
  END LOOP;

  IF v_amount_paid < v_net_total THEN
    RAISE EXCEPTION 'INSUFFICIENT_PAYMENT: Paid % is less than payable total %', v_amount_paid, v_net_total;
  END IF;

  v_change_amount := ROUND(v_amount_paid - v_net_total, 2);

  UPDATE public.sales
  SET
    gross_subtotal = v_gross_subtotal,
    item_discount_total = v_item_discount_total,
    invoice_discount_amount = v_invoice_discount_amount,
    tax_total = v_tax_total,
    net_total = v_net_total,
    cogs_total = v_cogs_total,
    amount_paid = v_amount_paid,
    change_amount = v_change_amount
  WHERE id = v_sale_id;

  INSERT INTO public.invoices (
    business_id, branch_id, sale_id, invoice_number, language,
    business_snapshot, customer_snapshot, issued_at
  )
  VALUES (
    v_business_id, v_branch_id, v_sale_id, v_invoice_number, v_settings.language,
    jsonb_build_object(
      'name', v_business.name,
      'email', v_business.email,
      'phone', v_business.phone,
      'address', v_business.address,
      'currency_code', v_settings.currency_code,
      'timezone', v_settings.timezone,
      'receipt_footer', v_settings.receipt_footer,
      'tax_label', v_settings.tax_label
    ),
    CASE
      WHEN v_customer.id IS NOT NULL THEN jsonb_build_object('id', v_customer.id, 'name', v_customer.name, 'phone', v_customer.phone, 'email', v_customer.email)
      ELSE NULL
    END,
    v_now
  )
  RETURNING id INTO v_invoice_id;

  IF v_customer_id IS NOT NULL THEN
    INSERT INTO public.customer_transactions (
      business_id, customer_id, sale_id, transaction_type, amount, occurred_at
    )
    VALUES (
      v_business_id, v_customer_id, v_sale_id, 'sale', v_net_total, v_now
    );
  END IF;

  INSERT INTO public.audit_logs (
    business_id, actor_user_id, action, entity_type, entity_id, new_values
  )
  VALUES (
    v_business_id, v_user_id, 'sale_completed', 'sales', v_sale_id,
    jsonb_build_object('sale_number', v_sale_number, 'invoice_number', v_invoice_number, 'net_total', v_net_total, 'cogs_total', v_cogs_total)
  );

  RETURN jsonb_build_object(
    'sale_id', v_sale_id,
    'invoice_id', v_invoice_id,
    'sale_number', v_sale_number,
    'invoice_number', v_invoice_number,
    'net_total', v_net_total,
    'change_amount', v_change_amount,
    'idempotent_replay', false
  );
END;
$$;

-- 5. Atomic Sales Return & Refund Processing (Validates quantities; restores stock)
CREATE OR REPLACE FUNCTION public.process_sales_return(p_payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_sale_id uuid := (p_payload->>'sale_id')::uuid;
  v_reason text := trim(COALESCE(p_payload->>'reason', ''));
  v_pay_method public.sale_payment_method := COALESCE((p_payload->>'payment_method')::public.sale_payment_method, 'cash');
  v_reference text := NULLIF(trim(p_payload->>'reference'), '');

  v_sale public.sales%ROWTYPE;
  v_settings public.business_settings%ROWTYPE;
  v_seq public.invoice_sequences%ROWTYPE;
  v_return_number text;
  v_return_id uuid;
  v_now timestamptz := timezone('utc', now());

  v_item jsonb;
  v_sale_item public.sale_items%ROWTYPE;
  v_prev_returned numeric(14, 4);
  v_ret_qty numeric(14, 4);
  v_restore boolean;
  v_line_refund numeric(14, 2);
  v_total_refund numeric(14, 2) := 0;
  v_total_sold_qty numeric(14, 4);
  v_total_ret_qty numeric(14, 4);
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required';
  END IF;

  IF char_length(v_reason) < 2 THEN
    RAISE EXCEPTION 'VALIDATION_ERROR: Return reason is required';
  END IF;

  IF jsonb_typeof(p_payload->'items') <> 'array' OR jsonb_array_length(p_payload->'items') = 0 THEN
    RAISE EXCEPTION 'VALIDATION_ERROR: At least one return item is required';
  END IF;

  SELECT * INTO v_sale FROM public.sales WHERE id = v_sale_id FOR UPDATE;
  IF v_sale.id IS NULL THEN
    RAISE EXCEPTION 'NOT_FOUND: Sale not found';
  END IF;

  IF NOT public.is_business_member(v_sale.business_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Access denied';
  END IF;

  IF NOT public.is_business_writable(v_sale.business_id) THEN
    RAISE EXCEPTION 'SUBSCRIPTION_EXPIRED: Active trial or subscription required';
  END IF;

  SELECT * INTO v_settings FROM public.business_settings WHERE business_id = v_sale.business_id;
  SELECT * INTO v_seq FROM public.invoice_sequences WHERE business_id = v_sale.business_id FOR UPDATE;

  v_return_number := v_settings.return_prefix || '-' || lpad((v_seq.last_return_number + 1)::text, 6, '0');
  UPDATE public.invoice_sequences
  SET last_return_number = last_return_number + 1, updated_at = v_now
  WHERE business_id = v_sale.business_id;

  INSERT INTO public.sales_returns (
    business_id, branch_id, sale_id, return_number, reason, total_refund_amount, returned_at, created_by
  )
  VALUES (
    v_sale.business_id, v_sale.branch_id, v_sale.id, v_return_number, v_reason, 0, v_now, v_user_id
  )
  RETURNING id INTO v_return_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_payload->'items')
  LOOP
    SELECT * INTO v_sale_item
    FROM public.sale_items
    WHERE id = (v_item->>'sale_item_id')::uuid AND sale_id = v_sale.id;

    IF v_sale_item.id IS NULL THEN
      RAISE EXCEPTION 'NOT_FOUND: Sale item does not belong to sale';
    END IF;

    v_ret_qty := (v_item->>'quantity_returned')::numeric;
    v_restore := COALESCE((v_item->>'restore_to_stock')::boolean, true);

    IF v_ret_qty IS NULL OR v_ret_qty <= 0 THEN
      RAISE EXCEPTION 'VALIDATION_ERROR: Returned quantity must be positive';
    END IF;

    SELECT COALESCE(SUM(sri.quantity_returned), 0) INTO v_prev_returned
    FROM public.sales_return_items sri
    WHERE sri.sale_item_id = v_sale_item.id;

    IF (v_prev_returned + v_ret_qty) > v_sale_item.quantity THEN
      RAISE EXCEPTION 'VALIDATION_ERROR: Return quantity exceeds original sold quantity for %', v_sale_item.product_name_snapshot;
    END IF;

    v_line_refund := COALESCE(
      (v_item->>'refund_amount')::numeric,
      ROUND(v_sale_item.line_net_total * (v_ret_qty / v_sale_item.quantity), 2)
    );

    IF v_line_refund < 0 THEN
      RAISE EXCEPTION 'VALIDATION_ERROR: Refund amount cannot be negative';
    END IF;

    INSERT INTO public.sales_return_items (
      business_id, sales_return_id, sale_item_id, product_id, batch_id,
      quantity_returned, refund_amount, restore_to_stock
    )
    VALUES (
      v_sale.business_id, v_return_id, v_sale_item.id, v_sale_item.product_id, v_sale_item.batch_id,
      v_ret_qty, v_line_refund, v_restore
    );

    IF v_restore THEN
      UPDATE public.stock_batches
      SET quantity_remaining = quantity_remaining + v_ret_qty
      WHERE id = v_sale_item.batch_id;

      INSERT INTO public.stock_movements (
        business_id, branch_id, product_id, batch_id,
        movement_type, quantity_delta, unit_cost,
        reference_type, reference_id, reason, created_by
      )
      VALUES (
        v_sale.business_id, v_sale.branch_id, v_sale_item.product_id, v_sale_item.batch_id,
        'return_in', v_ret_qty, v_sale_item.unit_cost_snapshot,
        'sales_returns', v_return_id, 'Return ' || v_return_number, v_user_id
      );

      UPDATE public.inventory_balances
      SET quantity_on_hand = quantity_on_hand + v_ret_qty, updated_at = v_now
      WHERE business_id = v_sale.business_id AND branch_id = v_sale.branch_id AND product_id = v_sale_item.product_id;
    END IF;

    v_total_refund := v_total_refund + v_line_refund;
  END LOOP;

  IF v_total_refund > v_sale.net_total THEN
    RAISE EXCEPTION 'VALIDATION_ERROR: Refund total exceeds original sale net total';
  END IF;

  UPDATE public.sales_returns
  SET total_refund_amount = v_total_refund
  WHERE id = v_return_id;

  INSERT INTO public.refunds (
    business_id, sales_return_id, payment_method, amount, reference, refunded_at, created_by
  )
  VALUES (
    v_sale.business_id, v_return_id, v_pay_method, v_total_refund, v_reference, v_now, v_user_id
  );

  SELECT COALESCE(SUM(quantity), 0) INTO v_total_sold_qty FROM public.sale_items WHERE sale_id = v_sale.id;
  SELECT COALESCE(SUM(sri.quantity_returned), 0) INTO v_total_ret_qty
  FROM public.sales_return_items sri
  JOIN public.sale_items si ON si.id = sri.sale_item_id
  WHERE si.sale_id = v_sale.id;

  UPDATE public.sales
  SET status = CASE
    WHEN v_total_ret_qty >= v_total_sold_qty THEN 'fully_returned'::public.sale_status
    ELSE 'partially_returned'::public.sale_status
  END
  WHERE id = v_sale.id;

  IF v_sale.customer_id IS NOT NULL THEN
    INSERT INTO public.customer_transactions (
      business_id, customer_id, sales_return_id, transaction_type, amount, occurred_at
    )
    VALUES (
      v_sale.business_id, v_sale.customer_id, v_return_id, 'refund', v_total_refund, v_now
    );
  END IF;

  INSERT INTO public.audit_logs (
    business_id, actor_user_id, action, entity_type, entity_id, new_values
  )
  VALUES (
    v_sale.business_id, v_user_id, 'sales_return_processed', 'sales_returns', v_return_id,
    jsonb_build_object('return_number', v_return_number, 'sale_id', v_sale.id, 'total_refund', v_total_refund)
  );

  RETURN jsonb_build_object(
    'sales_return_id', v_return_id,
    'return_number', v_return_number,
    'total_refund_amount', v_total_refund
  );
END;
$$;

-- 6. Safe Product Deletion (Only if no historical references exist)
CREATE OR REPLACE FUNCTION public.safe_delete_product(
  p_business_id uuid,
  p_product_id uuid
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_user_id uuid := auth.uid();
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required';
  END IF;

  IF NOT public.is_business_member(p_business_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Access denied';
  END IF;

  IF NOT public.is_business_writable(p_business_id) THEN
    RAISE EXCEPTION 'SUBSCRIPTION_EXPIRED: Active trial or subscription required';
  END IF;

  IF EXISTS (SELECT 1 FROM public.purchase_items WHERE product_id = p_product_id AND business_id = p_business_id)
     OR EXISTS (SELECT 1 FROM public.sale_items WHERE product_id = p_product_id AND business_id = p_business_id)
     OR EXISTS (SELECT 1 FROM public.stock_batches WHERE product_id = p_product_id AND business_id = p_business_id)
     OR EXISTS (SELECT 1 FROM public.stock_movements WHERE product_id = p_product_id AND business_id = p_business_id)
  THEN
    RAISE EXCEPTION 'PRODUCT_HAS_HISTORY: Archive this product instead of deleting it';
  END IF;

  DELETE FROM public.products
  WHERE id = p_product_id AND business_id = p_business_id;

  INSERT INTO public.audit_logs (business_id, actor_user_id, action, entity_type, entity_id)
  VALUES (p_business_id, v_user_id, 'product_deleted', 'products', p_product_id);

  RETURN true;
END;
$$;

-- 7. Trial Reminder Sync (30d / 7d / 1d deduplicated in-app alerts) & Read Marker
CREATE OR REPLACE FUNCTION public.sync_trial_reminders(p_business_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_sub public.subscriptions%ROWTYPE;
  v_days_left integer;
  v_now timestamptz := timezone('utc', now());
  v_eff_status public.subscription_status;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_business_member(p_business_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Access denied';
  END IF;

  SELECT * INTO v_sub FROM public.subscriptions WHERE business_id = p_business_id;
  IF v_sub.id IS NULL THEN
    RETURN jsonb_build_object('status', 'none');
  END IF;

  v_eff_status := public.effective_subscription_status(p_business_id);
  v_days_left := GREATEST(0, CEIL(EXTRACT(EPOCH FROM (v_sub.trial_end_at - v_now)) / 86400.0)::integer);

  IF v_sub.status = 'trialing' AND v_eff_status = 'trialing' THEN
    IF v_days_left <= 30 THEN
      INSERT INTO public.subscription_events (business_id, subscription_id, event_type, dedupe_key, payload)
      VALUES (p_business_id, v_sub.id, 'trial_reminder_30d', 'trial_reminder_30d', jsonb_build_object('days_remaining', v_days_left, 'trial_end_at', v_sub.trial_end_at))
      ON CONFLICT DO NOTHING;
    END IF;
    IF v_days_left <= 7 THEN
      INSERT INTO public.subscription_events (business_id, subscription_id, event_type, dedupe_key, payload)
      VALUES (p_business_id, v_sub.id, 'trial_reminder_7d', 'trial_reminder_7d', jsonb_build_object('days_remaining', v_days_left, 'trial_end_at', v_sub.trial_end_at))
      ON CONFLICT DO NOTHING;
    END IF;
    IF v_days_left <= 1 THEN
      INSERT INTO public.subscription_events (business_id, subscription_id, event_type, dedupe_key, payload)
      VALUES (p_business_id, v_sub.id, 'trial_reminder_1d', 'trial_reminder_1d', jsonb_build_object('days_remaining', v_days_left, 'trial_end_at', v_sub.trial_end_at))
      ON CONFLICT DO NOTHING;
    END IF;
  ELSIF v_eff_status = 'expired' AND v_sub.status <> 'expired' THEN
    UPDATE public.subscriptions SET status = 'expired' WHERE id = v_sub.id;
    INSERT INTO public.subscription_events (business_id, subscription_id, event_type, dedupe_key, payload)
    VALUES (p_business_id, v_sub.id, 'subscription_expired', 'expired_' || to_char(v_sub.expiry_date, 'YYYYMMDD'), jsonb_build_object('expired_at', v_sub.expiry_date))
    ON CONFLICT DO NOTHING;
  END IF;

  RETURN jsonb_build_object(
    'effective_status', v_eff_status,
    'trial_days_remaining', v_days_left,
    'trial_end_at', v_sub.trial_end_at
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mark_subscription_event_read(p_event_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_business_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required';
  END IF;

  SELECT business_id INTO v_business_id FROM public.subscription_events WHERE id = p_event_id;
  IF v_business_id IS NULL OR NOT public.is_business_member(v_business_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Access denied';
  END IF;

  UPDATE public.subscription_events SET is_read = true WHERE id = p_event_id;
END;
$$;

-- Restrict RPC execution to authenticated users only
REVOKE ALL ON FUNCTION public.create_business_with_trial(text, text, text, text, public.business_type, text, text, public.supported_language, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_business_with_trial(text, text, text, text, public.business_type, text, text, public.supported_language, text, text) TO authenticated;

REVOKE ALL ON FUNCTION public.receive_purchase(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.receive_purchase(uuid) TO authenticated;

REVOKE ALL ON FUNCTION public.adjust_stock(uuid, uuid, uuid, uuid, text, numeric, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.adjust_stock(uuid, uuid, uuid, uuid, text, numeric, text, text) TO authenticated;

REVOKE ALL ON FUNCTION public.complete_sale(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.complete_sale(jsonb) TO authenticated;

REVOKE ALL ON FUNCTION public.process_sales_return(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.process_sales_return(jsonb) TO authenticated;

REVOKE ALL ON FUNCTION public.safe_delete_product(uuid, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.safe_delete_product(uuid, uuid) TO authenticated;

REVOKE ALL ON FUNCTION public.sync_trial_reminders(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.sync_trial_reminders(uuid) TO authenticated;

REVOKE ALL ON FUNCTION public.mark_subscription_event_read(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.mark_subscription_event_read(uuid) TO authenticated;
