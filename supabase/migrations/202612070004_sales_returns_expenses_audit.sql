-- EzLook Migration 0004: Customers, Sales, Invoices, Returns, Expenses, Audit & Jobs

-- 1. Customers
CREATE TABLE public.customers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  name text NOT NULL CHECK (char_length(trim(name)) >= 1),
  phone text,
  email text,
  address text NOT NULL DEFAULT '',
  notes text NOT NULL DEFAULT '',
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  updated_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

CREATE INDEX idx_customers_business_id ON public.customers(business_id);
CREATE INDEX idx_customers_phone ON public.customers(business_id, phone) WHERE phone IS NOT NULL;

CREATE TRIGGER trg_customers_updated_at
  BEFORE UPDATE ON public.customers
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 2. Sales
CREATE TABLE public.sales (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  customer_id uuid REFERENCES public.customers(id) ON DELETE SET NULL,
  client_idempotency_key uuid NOT NULL,
  sale_number text NOT NULL,
  status public.sale_status NOT NULL DEFAULT 'completed',
  gross_subtotal numeric(14, 2) NOT NULL CHECK (gross_subtotal >= 0),
  item_discount_total numeric(14, 2) NOT NULL DEFAULT 0 CHECK (item_discount_total >= 0),
  invoice_discount_type public.discount_type NOT NULL DEFAULT 'none',
  invoice_discount_value numeric(14, 4) NOT NULL DEFAULT 0 CHECK (invoice_discount_value >= 0),
  invoice_discount_amount numeric(14, 2) NOT NULL DEFAULT 0 CHECK (invoice_discount_amount >= 0),
  tax_mode_snapshot public.tax_mode NOT NULL DEFAULT 'none',
  tax_total numeric(14, 2) NOT NULL DEFAULT 0 CHECK (tax_total >= 0),
  net_total numeric(14, 2) NOT NULL CHECK (net_total >= 0),
  cogs_total numeric(14, 2) NOT NULL DEFAULT 0 CHECK (cogs_total >= 0),
  amount_paid numeric(14, 2) NOT NULL CHECK (amount_paid >= net_total),
  change_amount numeric(14, 2) NOT NULL DEFAULT 0 CHECK (change_amount >= 0),
  notes text NOT NULL DEFAULT '',
  sold_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  created_by uuid NOT NULL REFERENCES public.user_profiles(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  UNIQUE (business_id, client_idempotency_key),
  UNIQUE (business_id, sale_number)
);

CREATE INDEX idx_sales_business_sold_at ON public.sales(business_id, sold_at DESC);
CREATE INDEX idx_sales_customer_id ON public.sales(customer_id);

-- 3. Sale Items (Batch-allocated, immutable snapshots)
CREATE TABLE public.sale_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  sale_id uuid NOT NULL REFERENCES public.sales(id) ON DELETE CASCADE,
  product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE RESTRICT,
  batch_id uuid NOT NULL REFERENCES public.stock_batches(id) ON DELETE RESTRICT,
  product_name_snapshot text NOT NULL,
  sku_snapshot text NOT NULL,
  unit_snapshot text NOT NULL,
  quantity numeric(14, 4) NOT NULL CHECK (quantity > 0),
  unit_price_snapshot numeric(14, 4) NOT NULL CHECK (unit_price_snapshot >= 0),
  unit_cost_snapshot numeric(14, 4) NOT NULL CHECK (unit_cost_snapshot >= 0),
  product_discount_type public.discount_type NOT NULL DEFAULT 'none',
  product_discount_value numeric(14, 4) NOT NULL DEFAULT 0 CHECK (product_discount_value >= 0),
  product_discount_amount numeric(14, 2) NOT NULL DEFAULT 0 CHECK (product_discount_amount >= 0),
  item_discount_type public.discount_type NOT NULL DEFAULT 'none',
  item_discount_value numeric(14, 4) NOT NULL DEFAULT 0 CHECK (item_discount_value >= 0),
  item_discount_amount numeric(14, 2) NOT NULL DEFAULT 0 CHECK (item_discount_amount >= 0),
  tax_rate_snapshot numeric(6, 4) NOT NULL DEFAULT 0 CHECK (tax_rate_snapshot >= 0),
  line_tax_amount numeric(14, 2) NOT NULL DEFAULT 0 CHECK (line_tax_amount >= 0),
  line_net_total numeric(14, 2) NOT NULL CHECK (line_net_total >= 0),
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

CREATE INDEX idx_sale_items_sale_id ON public.sale_items(sale_id);
CREATE INDEX idx_sale_items_product_id ON public.sale_items(business_id, product_id);

CREATE TRIGGER trg_sale_items_immutable
  BEFORE UPDATE OR DELETE ON public.sale_items
  FOR EACH ROW EXECUTE FUNCTION public.prevent_ledger_mutation();

-- 4. Sale Payments
CREATE TABLE public.sale_payments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  sale_id uuid NOT NULL REFERENCES public.sales(id) ON DELETE CASCADE,
  payment_method public.sale_payment_method NOT NULL,
  amount numeric(14, 2) NOT NULL CHECK (amount > 0),
  reference text,
  paid_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

CREATE INDEX idx_sale_payments_sale_id ON public.sale_payments(sale_id);

CREATE TRIGGER trg_sale_payments_immutable
  BEFORE UPDATE OR DELETE ON public.sale_payments
  FOR EACH ROW EXECUTE FUNCTION public.prevent_ledger_mutation();

-- 5. Sale Discounts (Detailed audit breakdown of product_default / item / invoice discounts)
CREATE TABLE public.sale_discounts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  sale_id uuid NOT NULL REFERENCES public.sales(id) ON DELETE CASCADE,
  sale_item_id uuid REFERENCES public.sale_items(id) ON DELETE CASCADE,
  discount_scope text NOT NULL CHECK (discount_scope IN ('product_default', 'item', 'invoice')),
  discount_type public.discount_type NOT NULL CHECK (discount_type IN ('percentage', 'fixed')),
  input_value numeric(14, 4) NOT NULL CHECK (input_value >= 0),
  applied_amount numeric(14, 2) NOT NULL CHECK (applied_amount >= 0),
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

CREATE INDEX idx_sale_discounts_sale_id ON public.sale_discounts(sale_id);

-- 6. Invoice Sequences
CREATE TABLE public.invoice_sequences (
  business_id uuid PRIMARY KEY REFERENCES public.businesses(id) ON DELETE CASCADE,
  last_invoice_number bigint NOT NULL DEFAULT 0 CHECK (last_invoice_number >= 0),
  last_sale_number bigint NOT NULL DEFAULT 0 CHECK (last_sale_number >= 0),
  last_purchase_number bigint NOT NULL DEFAULT 0 CHECK (last_purchase_number >= 0),
  last_return_number bigint NOT NULL DEFAULT 0 CHECK (last_return_number >= 0),
  updated_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

-- 7. Invoices (Immutable once issued)
CREATE TABLE public.invoices (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  sale_id uuid NOT NULL UNIQUE REFERENCES public.sales(id) ON DELETE RESTRICT,
  invoice_number text NOT NULL,
  language public.supported_language NOT NULL DEFAULT 'en',
  business_snapshot jsonb NOT NULL,
  customer_snapshot jsonb,
  issued_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  UNIQUE (business_id, invoice_number)
);

CREATE INDEX idx_invoices_business_issued ON public.invoices(business_id, issued_at DESC);

CREATE TRIGGER trg_invoices_immutable
  BEFORE UPDATE OR DELETE ON public.invoices
  FOR EACH ROW EXECUTE FUNCTION public.prevent_ledger_mutation();

-- 8. Sales Returns
CREATE TABLE public.sales_returns (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  sale_id uuid NOT NULL REFERENCES public.sales(id) ON DELETE RESTRICT,
  return_number text NOT NULL,
  reason text NOT NULL CHECK (char_length(trim(reason)) >= 2),
  total_refund_amount numeric(14, 2) NOT NULL CHECK (total_refund_amount >= 0),
  returned_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  created_by uuid NOT NULL REFERENCES public.user_profiles(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  UNIQUE (business_id, return_number)
);

CREATE INDEX idx_sales_returns_business_id ON public.sales_returns(business_id, returned_at DESC);
CREATE INDEX idx_sales_returns_sale_id ON public.sales_returns(sale_id);

-- 9. Sales Return Items
CREATE TABLE public.sales_return_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  sales_return_id uuid NOT NULL REFERENCES public.sales_returns(id) ON DELETE CASCADE,
  sale_item_id uuid NOT NULL REFERENCES public.sale_items(id) ON DELETE RESTRICT,
  product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE RESTRICT,
  batch_id uuid NOT NULL REFERENCES public.stock_batches(id) ON DELETE RESTRICT,
  quantity_returned numeric(14, 4) NOT NULL CHECK (quantity_returned > 0),
  refund_amount numeric(14, 2) NOT NULL CHECK (refund_amount >= 0),
  restore_to_stock boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

CREATE INDEX idx_sales_return_items_sale_item ON public.sales_return_items(sale_item_id);

-- 10. Refunds
CREATE TABLE public.refunds (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  sales_return_id uuid NOT NULL REFERENCES public.sales_returns(id) ON DELETE RESTRICT,
  payment_method public.sale_payment_method NOT NULL DEFAULT 'cash',
  amount numeric(14, 2) NOT NULL CHECK (amount >= 0),
  reference text,
  refunded_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  created_by uuid NOT NULL REFERENCES public.user_profiles(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

CREATE INDEX idx_refunds_business_id ON public.refunds(business_id, refunded_at DESC);

-- 11. Customer Transactions
CREATE TABLE public.customer_transactions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  customer_id uuid NOT NULL REFERENCES public.customers(id) ON DELETE CASCADE,
  sale_id uuid REFERENCES public.sales(id) ON DELETE RESTRICT,
  sales_return_id uuid REFERENCES public.sales_returns(id) ON DELETE RESTRICT,
  transaction_type text NOT NULL CHECK (transaction_type IN ('sale', 'refund')),
  amount numeric(14, 2) NOT NULL CHECK (amount >= 0),
  occurred_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

CREATE INDEX idx_customer_transactions_customer ON public.customer_transactions(business_id, customer_id, occurred_at DESC);

-- 12. Expense Categories & Expenses
CREATE TABLE public.expense_categories (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  name text NOT NULL CHECK (char_length(trim(name)) >= 1),
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

CREATE UNIQUE INDEX uq_expense_categories_name ON public.expense_categories(business_id, lower(trim(name)));

CREATE TABLE public.expenses (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  expense_category_id uuid NOT NULL REFERENCES public.expense_categories(id) ON DELETE RESTRICT,
  amount numeric(14, 2) NOT NULL CHECK (amount > 0),
  expense_date date NOT NULL DEFAULT CURRENT_DATE,
  description text NOT NULL CHECK (char_length(trim(description)) >= 1),
  attachment_path text,
  created_by uuid NOT NULL REFERENCES public.user_profiles(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  updated_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

CREATE INDEX idx_expenses_business_date ON public.expenses(business_id, expense_date DESC);

CREATE TRIGGER trg_expenses_updated_at
  BEFORE UPDATE ON public.expenses
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 13. Audit Logs, Export Jobs, Import Jobs
CREATE TABLE public.audit_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  actor_user_id uuid REFERENCES public.user_profiles(id) ON DELETE SET NULL,
  action text NOT NULL,
  entity_type text NOT NULL,
  entity_id uuid,
  old_values jsonb,
  new_values jsonb,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

CREATE INDEX idx_audit_logs_business_created ON public.audit_logs(business_id, created_at DESC);

CREATE TRIGGER trg_audit_logs_immutable
  BEFORE UPDATE OR DELETE ON public.audit_logs
  FOR EACH ROW EXECUTE FUNCTION public.prevent_ledger_mutation();

CREATE TABLE public.export_jobs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  requested_by uuid NOT NULL REFERENCES public.user_profiles(id) ON DELETE RESTRICT,
  export_type public.export_type NOT NULL,
  status public.job_status NOT NULL DEFAULT 'processing',
  file_name text NOT NULL,
  record_counts jsonb NOT NULL DEFAULT '{}'::jsonb,
  error_message text,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  completed_at timestamptz
);

CREATE INDEX idx_export_jobs_business_created ON public.export_jobs(business_id, created_at DESC);

CREATE TABLE public.import_jobs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  requested_by uuid NOT NULL REFERENCES public.user_profiles(id) ON DELETE RESTRICT,
  import_type public.import_type NOT NULL,
  status public.job_status NOT NULL DEFAULT 'pending',
  file_name text NOT NULL,
  total_rows integer NOT NULL DEFAULT 0 CHECK (total_rows >= 0),
  inserted_rows integer NOT NULL DEFAULT 0 CHECK (inserted_rows >= 0),
  skipped_rows integer NOT NULL DEFAULT 0 CHECK (skipped_rows >= 0),
  error_summary jsonb NOT NULL DEFAULT '[]'::jsonb,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  completed_at timestamptz
);

CREATE INDEX idx_import_jobs_business_created ON public.import_jobs(business_id, created_at DESC);
