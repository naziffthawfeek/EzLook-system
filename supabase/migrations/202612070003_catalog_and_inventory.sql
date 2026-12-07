-- EzLook Migration 0003: Products, Categories, Suppliers, Purchases, and Inventory Ledger

-- 1. Categories
CREATE TABLE public.categories (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  name text NOT NULL CHECK (char_length(trim(name)) >= 1),
  description text NOT NULL DEFAULT '',
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  updated_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

CREATE UNIQUE INDEX uq_categories_business_name ON public.categories(business_id, lower(trim(name)));
CREATE INDEX idx_categories_business_id ON public.categories(business_id);

CREATE TRIGGER trg_categories_updated_at
  BEFORE UPDATE ON public.categories
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 2. Measurement Units
CREATE TABLE public.units (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  name text NOT NULL CHECK (char_length(trim(name)) >= 1),
  symbol text NOT NULL CHECK (char_length(trim(symbol)) >= 1),
  allow_decimal boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  updated_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

CREATE UNIQUE INDEX uq_units_business_symbol ON public.units(business_id, lower(trim(symbol)));
CREATE INDEX idx_units_business_id ON public.units(business_id);

CREATE TRIGGER trg_units_updated_at
  BEFORE UPDATE ON public.units
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 3. Products
CREATE TABLE public.products (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  category_id uuid REFERENCES public.categories(id) ON DELETE SET NULL,
  unit_id uuid NOT NULL REFERENCES public.units(id) ON DELETE RESTRICT,
  sku text NOT NULL CHECK (char_length(trim(sku)) >= 1),
  primary_barcode text,
  name text NOT NULL CHECK (char_length(trim(name)) >= 1),
  description text NOT NULL DEFAULT '',
  cost_price numeric(14, 4) NOT NULL DEFAULT 0 CHECK (cost_price >= 0),
  selling_price numeric(14, 4) NOT NULL CHECK (selling_price >= 0),
  default_discount_type public.discount_type NOT NULL DEFAULT 'none',
  default_discount_value numeric(14, 4) NOT NULL DEFAULT 0 CHECK (default_discount_value >= 0),
  tax_rate numeric(6, 4) CHECK (tax_rate IS NULL OR (tax_rate >= 0 AND tax_rate <= 100)),
  is_tax_exempt boolean NOT NULL DEFAULT false,
  min_stock_level numeric(14, 4) NOT NULL DEFAULT 0 CHECK (min_stock_level >= 0),
  track_batches boolean NOT NULL DEFAULT true,
  status public.product_status NOT NULL DEFAULT 'active',
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  updated_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  CHECK (
    (default_discount_type = 'none' AND default_discount_value = 0)
    OR (default_discount_type = 'percentage' AND default_discount_value <= 100)
    OR (default_discount_type = 'fixed' AND default_discount_value <= selling_price)
  )
);

CREATE UNIQUE INDEX uq_products_business_sku ON public.products(business_id, lower(trim(sku)));
CREATE INDEX idx_products_business_status ON public.products(business_id, status);
CREATE INDEX idx_products_business_category ON public.products(business_id, category_id);
CREATE INDEX idx_products_barcode ON public.products(business_id, primary_barcode) WHERE primary_barcode IS NOT NULL;

CREATE TRIGGER trg_products_updated_at
  BEFORE UPDATE ON public.products
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 4. Barcodes (supports primary + future multi-barcode / advanced barcode entitlement)
CREATE TABLE public.barcodes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  barcode_value text NOT NULL CHECK (char_length(trim(barcode_value)) >= 1),
  is_primary boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  UNIQUE (business_id, barcode_value)
);

CREATE INDEX idx_barcodes_product_id ON public.barcodes(product_id);

-- 5. Suppliers
CREATE TABLE public.suppliers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  name text NOT NULL CHECK (char_length(trim(name)) >= 1),
  contact_person text,
  phone text,
  email text,
  address text NOT NULL DEFAULT '',
  notes text NOT NULL DEFAULT '',
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  updated_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

CREATE INDEX idx_suppliers_business_id ON public.suppliers(business_id);

CREATE TRIGGER trg_suppliers_updated_at
  BEFORE UPDATE ON public.suppliers
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 6. Purchases
CREATE TABLE public.purchases (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  supplier_id uuid REFERENCES public.suppliers(id) ON DELETE SET NULL,
  reference_number text NOT NULL,
  purchase_date date NOT NULL DEFAULT CURRENT_DATE,
  status public.purchase_status NOT NULL DEFAULT 'draft',
  subtotal numeric(14, 2) NOT NULL DEFAULT 0 CHECK (subtotal >= 0),
  discount_total numeric(14, 2) NOT NULL DEFAULT 0 CHECK (discount_total >= 0),
  total_amount numeric(14, 2) NOT NULL DEFAULT 0 CHECK (total_amount >= 0),
  notes text NOT NULL DEFAULT '',
  received_at timestamptz,
  created_by uuid NOT NULL REFERENCES public.user_profiles(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  updated_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  UNIQUE (business_id, reference_number)
);

CREATE INDEX idx_purchases_business_date ON public.purchases(business_id, purchase_date DESC);
CREATE INDEX idx_purchases_supplier_id ON public.purchases(supplier_id);

CREATE TRIGGER trg_purchases_updated_at
  BEFORE UPDATE ON public.purchases
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 7. Purchase Items
CREATE TABLE public.purchase_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  purchase_id uuid NOT NULL REFERENCES public.purchases(id) ON DELETE CASCADE,
  product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE RESTRICT,
  quantity numeric(14, 4) NOT NULL CHECK (quantity > 0),
  unit_cost numeric(14, 4) NOT NULL CHECK (unit_cost >= 0),
  line_total numeric(14, 2) NOT NULL CHECK (line_total >= 0),
  batch_number text,
  manufactured_date date,
  expiry_date date,
  selling_price numeric(14, 4) CHECK (selling_price IS NULL OR selling_price >= 0),
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  CHECK (manufactured_date IS NULL OR expiry_date IS NULL OR expiry_date >= manufactured_date)
);

CREATE INDEX idx_purchase_items_purchase_id ON public.purchase_items(purchase_id);
CREATE INDEX idx_purchase_items_product_id ON public.purchase_items(product_id);

-- 8. Supplier Payments
CREATE TABLE public.supplier_payments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  supplier_id uuid NOT NULL REFERENCES public.suppliers(id) ON DELETE RESTRICT,
  purchase_id uuid REFERENCES public.purchases(id) ON DELETE SET NULL,
  amount numeric(14, 2) NOT NULL CHECK (amount > 0),
  payment_method public.sale_payment_method NOT NULL DEFAULT 'cash',
  payment_date date NOT NULL DEFAULT CURRENT_DATE,
  reference text,
  notes text NOT NULL DEFAULT '',
  created_by uuid NOT NULL REFERENCES public.user_profiles(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

CREATE INDEX idx_supplier_payments_business_id ON public.supplier_payments(business_id);
CREATE INDEX idx_supplier_payments_supplier_id ON public.supplier_payments(supplier_id);

-- 9. Stock Batches (Supports FEFO & Pharmacy expiry tracking)
CREATE TABLE public.stock_batches (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE RESTRICT,
  supplier_id uuid REFERENCES public.suppliers(id) ON DELETE SET NULL,
  purchase_item_id uuid REFERENCES public.purchase_items(id) ON DELETE SET NULL,
  batch_number text NOT NULL DEFAULT 'DEFAULT',
  manufactured_date date,
  expiry_date date,
  unit_cost numeric(14, 4) NOT NULL CHECK (unit_cost >= 0),
  selling_price numeric(14, 4) CHECK (selling_price IS NULL OR selling_price >= 0),
  quantity_received numeric(14, 4) NOT NULL CHECK (quantity_received > 0),
  quantity_remaining numeric(14, 4) NOT NULL CHECK (quantity_remaining >= 0 AND quantity_remaining <= quantity_received),
  received_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

CREATE INDEX idx_stock_batches_fefo
  ON public.stock_batches(business_id, branch_id, product_id, expiry_date ASC NULLS LAST, received_at ASC)
  WHERE quantity_remaining > 0;
CREATE INDEX idx_stock_batches_expiry
  ON public.stock_batches(business_id, expiry_date)
  WHERE quantity_remaining > 0 AND expiry_date IS NOT NULL;

-- 10. Product Prices (Price history & optional batch overrides)
CREATE TABLE public.product_prices (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE CASCADE,
  batch_id uuid REFERENCES public.stock_batches(id) ON DELETE CASCADE,
  cost_price numeric(14, 4) NOT NULL CHECK (cost_price >= 0),
  selling_price numeric(14, 4) NOT NULL CHECK (selling_price >= 0),
  effective_from timestamptz NOT NULL DEFAULT timezone('utc', now()),
  effective_to timestamptz,
  is_current boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

CREATE INDEX idx_product_prices_product ON public.product_prices(business_id, product_id, is_current);

-- 11. Product Discounts (Supports future batch-scoped promos without bleeding across batches)
CREATE TABLE public.product_discounts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  batch_id uuid REFERENCES public.stock_batches(id) ON DELETE CASCADE,
  discount_type public.discount_type NOT NULL CHECK (discount_type IN ('percentage', 'fixed')),
  discount_value numeric(14, 4) NOT NULL CHECK (discount_value >= 0),
  starts_at timestamptz,
  ends_at timestamptz,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  updated_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

CREATE INDEX idx_product_discounts_active ON public.product_discounts(business_id, product_id, batch_id) WHERE is_active = true;

CREATE TRIGGER trg_product_discounts_updated_at
  BEFORE UPDATE ON public.product_discounts
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 12. Stock Movements (Authoritative Append-Only Ledger)
CREATE TABLE public.stock_movements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE RESTRICT,
  batch_id uuid REFERENCES public.stock_batches(id) ON DELETE RESTRICT,
  movement_type public.stock_movement_type NOT NULL,
  quantity_delta numeric(14, 4) NOT NULL CHECK (quantity_delta <> 0),
  unit_cost numeric(14, 4) NOT NULL DEFAULT 0 CHECK (unit_cost >= 0),
  reference_type text NOT NULL,
  reference_id uuid,
  reason text,
  created_by uuid NOT NULL REFERENCES public.user_profiles(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

CREATE INDEX idx_stock_movements_product ON public.stock_movements(business_id, product_id, created_at DESC);
CREATE INDEX idx_stock_movements_batch ON public.stock_movements(batch_id);

CREATE OR REPLACE FUNCTION public.prevent_ledger_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'IMMUTABLE_RECORD: % cannot be updated or deleted', TG_TABLE_NAME;
END;
$$;

CREATE TRIGGER trg_stock_movements_immutable
  BEFORE UPDATE OR DELETE ON public.stock_movements
  FOR EACH ROW EXECUTE FUNCTION public.prevent_ledger_mutation();

-- 13. Stock Adjustments (Mandatory reason required)
CREATE TABLE public.stock_adjustments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE RESTRICT,
  batch_id uuid NOT NULL REFERENCES public.stock_batches(id) ON DELETE RESTRICT,
  adjustment_type text NOT NULL CHECK (adjustment_type IN ('increase', 'decrease')),
  quantity numeric(14, 4) NOT NULL CHECK (quantity > 0),
  reason text NOT NULL CHECK (char_length(trim(reason)) >= 3),
  notes text NOT NULL DEFAULT '',
  created_by uuid NOT NULL REFERENCES public.user_profiles(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

CREATE INDEX idx_stock_adjustments_business ON public.stock_adjustments(business_id, created_at DESC);

-- 14. Inventory Balances (Synchronized summary maintained solely by database RPCs)
CREATE TABLE public.inventory_balances (
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE CASCADE,
  product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  quantity_on_hand numeric(14, 4) NOT NULL DEFAULT 0 CHECK (quantity_on_hand >= 0),
  updated_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  PRIMARY KEY (business_id, branch_id, product_id)
);

CREATE INDEX idx_inventory_balances_product ON public.inventory_balances(business_id, product_id);
