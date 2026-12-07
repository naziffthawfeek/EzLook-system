-- EzLook Migration 0005: Row Level Security (RLS) and Security Helpers

-- 1. Security Helper Functions (SECURITY DEFINER with locked search_path)
CREATE OR REPLACE FUNCTION public.is_business_member(p_business_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.business_members bm
    WHERE bm.business_id = p_business_id
      AND bm.user_id = auth.uid()
      AND bm.status = 'active'
  );
$$;

CREATE OR REPLACE FUNCTION public.is_business_owner(p_business_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.business_members bm
    WHERE bm.business_id = p_business_id
      AND bm.user_id = auth.uid()
      AND bm.role = 'owner'
      AND bm.status = 'active'
  );
$$;

CREATE OR REPLACE FUNCTION public.effective_subscription_status(p_business_id uuid)
RETURNS public.subscription_status
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT
    CASE
      WHEN s.id IS NULL THEN 'expired'::public.subscription_status
      WHEN s.status IN ('expired', 'cancelled') THEN s.status
      WHEN s.status = 'trialing' AND timezone('utc', now()) > s.trial_end_at THEN 'expired'::public.subscription_status
      WHEN s.status = 'active' AND s.current_period_end IS NOT NULL AND timezone('utc', now()) > s.current_period_end THEN 'expired'::public.subscription_status
      WHEN timezone('utc', now()) > s.expiry_date THEN 'expired'::public.subscription_status
      ELSE s.status
    END
  FROM public.subscriptions s
  WHERE s.business_id = p_business_id
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.is_business_writable(p_business_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT COALESCE(
    public.effective_subscription_status(p_business_id) IN ('trialing', 'active'),
    false
  );
$$;

CREATE OR REPLACE FUNCTION public.has_business_entitlement(
  p_business_id uuid,
  p_feature public.entitlement_key
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT
    public.is_business_writable(p_business_id)
    AND EXISTS (
      SELECT 1
      FROM public.feature_entitlements fe
      WHERE fe.business_id = p_business_id
        AND fe.feature_key = p_feature
        AND fe.is_enabled = true
        AND (fe.expires_at IS NULL OR fe.expires_at > timezone('utc', now()))
    );
$$;

-- 2. Enable RLS on ALL tables
ALTER TABLE public.user_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.businesses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.branches ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.business_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.business_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.subscription_plans ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.subscriptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.subscription_payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.feature_entitlements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.subscription_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.units ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.products ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.barcodes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.suppliers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.purchases ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.purchase_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.supplier_payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.stock_batches ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_prices ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_discounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.stock_movements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.stock_adjustments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inventory_balances ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sales ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sale_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sale_payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sale_discounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.invoice_sequences ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.invoices ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sales_returns ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sales_return_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.refunds ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer_transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.expense_categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.expenses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.export_jobs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.import_jobs ENABLE ROW LEVEL SECURITY;

-- 3. Identity & Plan Policies
CREATE POLICY "user_profiles_select_own"
  ON public.user_profiles FOR SELECT
  TO authenticated
  USING (id = auth.uid());

CREATE POLICY "user_profiles_insert_own"
  ON public.user_profiles FOR INSERT
  TO authenticated
  WITH CHECK (id = auth.uid());

CREATE POLICY "user_profiles_update_own"
  ON public.user_profiles FOR UPDATE
  TO authenticated
  USING (id = auth.uid())
  WITH CHECK (id = auth.uid());

CREATE POLICY "subscription_plans_read_active"
  ON public.subscription_plans FOR SELECT
  TO authenticated
  USING (is_active = true);

-- 4. Business & Settings Policies
CREATE POLICY "businesses_select_member"
  ON public.businesses FOR SELECT
  TO authenticated
  USING (public.is_business_member(id));

CREATE POLICY "businesses_update_owner"
  ON public.businesses FOR UPDATE
  TO authenticated
  USING (public.is_business_owner(id))
  WITH CHECK (public.is_business_owner(id));

CREATE POLICY "branches_select_member"
  ON public.branches FOR SELECT
  TO authenticated
  USING (public.is_business_member(business_id));

CREATE POLICY "branches_update_owner_writable"
  ON public.branches FOR UPDATE
  TO authenticated
  USING (public.is_business_owner(business_id) AND public.is_business_writable(business_id))
  WITH CHECK (public.is_business_owner(business_id) AND public.is_business_writable(business_id));

CREATE POLICY "business_members_select_member"
  ON public.business_members FOR SELECT
  TO authenticated
  USING (public.is_business_member(business_id));

CREATE POLICY "business_settings_select_member"
  ON public.business_settings FOR SELECT
  TO authenticated
  USING (public.is_business_member(business_id));

CREATE POLICY "business_settings_update_owner"
  ON public.business_settings FOR UPDATE
  TO authenticated
  USING (public.is_business_owner(business_id))
  WITH CHECK (public.is_business_owner(business_id));

-- 5. Subscription & Entitlement Policies (Read-only for clients; written by backend RPC/Edge)
CREATE POLICY "subscriptions_select_member"
  ON public.subscriptions FOR SELECT
  TO authenticated
  USING (public.is_business_member(business_id));

CREATE POLICY "subscription_payments_select_member"
  ON public.subscription_payments FOR SELECT
  TO authenticated
  USING (public.is_business_member(business_id));

CREATE POLICY "feature_entitlements_select_member"
  ON public.feature_entitlements FOR SELECT
  TO authenticated
  USING (public.is_business_member(business_id));

CREATE POLICY "subscription_events_select_member"
  ON public.subscription_events FOR SELECT
  TO authenticated
  USING (public.is_business_member(business_id));

-- 6. Standard Operational Tables (Read always allowed for member; writes require writable subscription)
CREATE POLICY "categories_select" ON public.categories FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "categories_insert" ON public.categories FOR INSERT TO authenticated WITH CHECK (public.is_business_member(business_id) AND public.is_business_writable(business_id));
CREATE POLICY "categories_update" ON public.categories FOR UPDATE TO authenticated USING (public.is_business_member(business_id) AND public.is_business_writable(business_id)) WITH CHECK (public.is_business_member(business_id) AND public.is_business_writable(business_id));

CREATE POLICY "units_select" ON public.units FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "units_insert" ON public.units FOR INSERT TO authenticated WITH CHECK (public.is_business_member(business_id) AND public.is_business_writable(business_id));
CREATE POLICY "units_update" ON public.units FOR UPDATE TO authenticated USING (public.is_business_member(business_id) AND public.is_business_writable(business_id)) WITH CHECK (public.is_business_member(business_id) AND public.is_business_writable(business_id));

CREATE POLICY "products_select" ON public.products FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "products_insert" ON public.products FOR INSERT TO authenticated WITH CHECK (public.is_business_member(business_id) AND public.is_business_writable(business_id));
CREATE POLICY "products_update" ON public.products FOR UPDATE TO authenticated USING (public.is_business_member(business_id) AND public.is_business_writable(business_id)) WITH CHECK (public.is_business_member(business_id) AND public.is_business_writable(business_id));

CREATE POLICY "barcodes_select" ON public.barcodes FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "barcodes_insert" ON public.barcodes FOR INSERT TO authenticated WITH CHECK (public.is_business_member(business_id) AND public.is_business_writable(business_id));
CREATE POLICY "barcodes_delete" ON public.barcodes FOR DELETE TO authenticated USING (public.is_business_member(business_id) AND public.is_business_writable(business_id));

CREATE POLICY "product_prices_select" ON public.product_prices FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "product_prices_insert" ON public.product_prices FOR INSERT TO authenticated WITH CHECK (public.is_business_member(business_id) AND public.is_business_writable(business_id));

CREATE POLICY "product_discounts_select" ON public.product_discounts FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "product_discounts_insert" ON public.product_discounts FOR INSERT TO authenticated WITH CHECK (public.is_business_member(business_id) AND public.is_business_writable(business_id));
CREATE POLICY "product_discounts_update" ON public.product_discounts FOR UPDATE TO authenticated USING (public.is_business_member(business_id) AND public.is_business_writable(business_id)) WITH CHECK (public.is_business_member(business_id) AND public.is_business_writable(business_id));

CREATE POLICY "suppliers_select" ON public.suppliers FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "suppliers_insert" ON public.suppliers FOR INSERT TO authenticated WITH CHECK (public.is_business_member(business_id) AND public.is_business_writable(business_id));
CREATE POLICY "suppliers_update" ON public.suppliers FOR UPDATE TO authenticated USING (public.is_business_member(business_id) AND public.is_business_writable(business_id)) WITH CHECK (public.is_business_member(business_id) AND public.is_business_writable(business_id));

CREATE POLICY "purchases_select" ON public.purchases FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "purchases_insert" ON public.purchases FOR INSERT TO authenticated WITH CHECK (public.is_business_member(business_id) AND public.is_business_writable(business_id) AND status IN ('draft', 'confirmed'));
CREATE POLICY "purchases_update" ON public.purchases FOR UPDATE TO authenticated USING (public.is_business_member(business_id) AND public.is_business_writable(business_id) AND status IN ('draft', 'confirmed')) WITH CHECK (public.is_business_member(business_id) AND public.is_business_writable(business_id) AND status IN ('draft', 'confirmed', 'cancelled'));

CREATE POLICY "purchase_items_select" ON public.purchase_items FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "purchase_items_insert" ON public.purchase_items FOR INSERT TO authenticated WITH CHECK (
  public.is_business_member(business_id)
  AND public.is_business_writable(business_id)
  AND EXISTS (SELECT 1 FROM public.purchases p WHERE p.id = purchase_id AND p.business_id = business_id AND p.status IN ('draft', 'confirmed'))
);
CREATE POLICY "purchase_items_delete" ON public.purchase_items FOR DELETE TO authenticated USING (
  public.is_business_member(business_id)
  AND public.is_business_writable(business_id)
  AND EXISTS (SELECT 1 FROM public.purchases p WHERE p.id = purchase_id AND p.business_id = business_id AND p.status IN ('draft', 'confirmed'))
);

CREATE POLICY "supplier_payments_select" ON public.supplier_payments FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "supplier_payments_insert" ON public.supplier_payments FOR INSERT TO authenticated WITH CHECK (public.is_business_member(business_id) AND public.is_business_writable(business_id));

-- 7. Authoritative Inventory & Billing Tables (SELECT only; mutated exclusively via RPCs)
CREATE POLICY "stock_batches_select" ON public.stock_batches FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "stock_movements_select" ON public.stock_movements FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "stock_adjustments_select" ON public.stock_adjustments FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "inventory_balances_select" ON public.inventory_balances FOR SELECT TO authenticated USING (public.is_business_member(business_id));

CREATE POLICY "customers_select" ON public.customers FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "customers_insert" ON public.customers FOR INSERT TO authenticated WITH CHECK (public.is_business_member(business_id) AND public.is_business_writable(business_id));
CREATE POLICY "customers_update" ON public.customers FOR UPDATE TO authenticated USING (public.is_business_member(business_id) AND public.is_business_writable(business_id)) WITH CHECK (public.is_business_member(business_id) AND public.is_business_writable(business_id));

CREATE POLICY "sales_select" ON public.sales FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "sale_items_select" ON public.sale_items FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "sale_payments_select" ON public.sale_payments FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "sale_discounts_select" ON public.sale_discounts FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "invoice_sequences_select" ON public.invoice_sequences FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "invoices_select" ON public.invoices FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "sales_returns_select" ON public.sales_returns FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "sales_return_items_select" ON public.sales_return_items FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "refunds_select" ON public.refunds FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "customer_transactions_select" ON public.customer_transactions FOR SELECT TO authenticated USING (public.is_business_member(business_id));

-- 8. Expenses
CREATE POLICY "expense_categories_select" ON public.expense_categories FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "expense_categories_insert" ON public.expense_categories FOR INSERT TO authenticated WITH CHECK (public.is_business_member(business_id) AND public.is_business_writable(business_id));
CREATE POLICY "expense_categories_update" ON public.expense_categories FOR UPDATE TO authenticated USING (public.is_business_member(business_id) AND public.is_business_writable(business_id)) WITH CHECK (public.is_business_member(business_id) AND public.is_business_writable(business_id));

CREATE POLICY "expenses_select" ON public.expenses FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "expenses_insert" ON public.expenses FOR INSERT TO authenticated WITH CHECK (public.is_business_member(business_id) AND public.is_business_writable(business_id));
CREATE POLICY "expenses_update" ON public.expenses FOR UPDATE TO authenticated USING (public.is_business_member(business_id) AND public.is_business_writable(business_id)) WITH CHECK (public.is_business_member(business_id) AND public.is_business_writable(business_id));

-- 9. Audit Logs, Exports (Always Allowed Regardless of Subscription Expiry), and Imports
CREATE POLICY "audit_logs_select" ON public.audit_logs FOR SELECT TO authenticated USING (public.is_business_member(business_id));

CREATE POLICY "export_jobs_select" ON public.export_jobs FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "export_jobs_insert" ON public.export_jobs FOR INSERT TO authenticated WITH CHECK (public.is_business_member(business_id) AND requested_by = auth.uid());
CREATE POLICY "export_jobs_update" ON public.export_jobs FOR UPDATE TO authenticated USING (public.is_business_member(business_id) AND requested_by = auth.uid()) WITH CHECK (public.is_business_member(business_id) AND requested_by = auth.uid());

CREATE POLICY "import_jobs_select" ON public.import_jobs FOR SELECT TO authenticated USING (public.is_business_member(business_id));
CREATE POLICY "import_jobs_insert" ON public.import_jobs FOR INSERT TO authenticated WITH CHECK (public.is_business_member(business_id) AND public.is_business_writable(business_id) AND requested_by = auth.uid());
CREATE POLICY "import_jobs_update" ON public.import_jobs FOR UPDATE TO authenticated USING (public.is_business_member(business_id) AND public.is_business_writable(business_id) AND requested_by = auth.uid()) WITH CHECK (public.is_business_member(business_id) AND public.is_business_writable(business_id) AND requested_by = auth.uid());
