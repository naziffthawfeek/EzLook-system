# EzLook — Initial Database & Entity Relationship Design

**Database Engine:** PostgreSQL 15+ (via Supabase)  
**Timezone Standard:** All `timestamptz` stored in UTC; converted to `business_settings.timezone` (e.g., `Asia/Colombo`) for display and daily/weekly/monthly reporting buckets.  
**Financial Precision:** `NUMERIC(14, 4)` for unit costs/prices and `NUMERIC(14, 2)` for monetary totals; never `float`/`double precision`.

---

## 1. Entity Relationship Diagram (Core Overview)

```mermaid
erDiagram
    user_profiles ||--o{ business_members : "belongs via"
    businesses ||--o{ branches : "owns"
    businesses ||--o{ business_members : "has"
    businesses ||--|| business_settings : "configures"
    businesses ||--o{ subscriptions : "subscribes"
    subscription_plans ||--o{ subscriptions : "defines"
    subscriptions ||--o{ subscription_payments : "records"
    subscriptions ||--o{ feature_entitlements : "grants"
    subscriptions ||--o{ subscription_events : "logs"

    businesses ||--o{ categories : "organizes"
    businesses ||--o{ units : "uses"
    businesses ||--o{ products : "sells"
    categories ||--o{ products : "categorizes"
    units ||--o{ products : "measures"
    products ||--o{ product_prices : "has"
    products ||--o{ product_discounts : "has"
    products ||--o{ barcodes : "identifies"

    businesses ||--o{ suppliers : "buys from"
    suppliers ||--o{ purchases : "supplies"
    purchases ||--o{ purchase_items : "contains"
    purchases ||--o{ supplier_payments : "paid via"
    products ||--o{ purchase_items : "restocks"

    businesses ||--o{ stock_batches : "holds"
    products ||--o{ stock_batches : "tracked in"
    purchase_items ||--o| stock_batches : "creates"
    stock_batches ||--o{ stock_movements : "ledger"
    products ||--o{ stock_adjustments : "adjusted by"
    products ||--o{ inventory_balances : "summarizes"

    businesses ||--o{ customers : "serves"
    customers ||--o{ customer_transactions : "has"
    businesses ||--o{ sales : "processes"
    customers ||--o{ sales : "buys"
    sales ||--o{ sale_items : "contains"
    sales ||--o{ sale_payments : "settled by"
    sales ||--o{ sale_discounts : "applies"
    sales ||--|| invoices : "issues"

    sales ||--o{ sales_returns : "reversed by"
    sales_returns ||--o{ sales_return_items : "returns"
    sales_returns ||--o{ refunds : "refunds"

    businesses ||--o{ expense_categories : "classifies"
    expense_categories ||--o{ expenses : "groups"
    businesses ||--o{ audit_logs : "audits"
    businesses ||--o{ export_jobs : "exports"
    businesses ||--o{ import_jobs : "imports"
```

---

## 2. Table Groups & Responsibilities

### Group A — Business & Identity
- `user_profiles`: `id` (PK, FK -> `auth.users.id`), `full_name`, `phone`, `preferred_language` (`en` | `si` | `ta`), `created_at`, `updated_at`.
- `businesses`: `id` (PK, UUID), `name`, `owner_user_id` (FK -> `user_profiles`), `business_type` (`grocery` | `pharmacy` | `supermarket` | `general_retail`), `country_code`, `email`, `phone`, `address`, `status`, `created_at`, `updated_at`.
- `branches`: `id`, `business_id` (FK), `name`, `code`, `address`, `phone`, `is_default`, `is_active`, `created_at`, `updated_at`. *(V1 creates 1 default branch per business).*
- `business_members`: `id`, `business_id` (FK), `user_id` (FK), `branch_id` (nullable FK), `role` (`owner` in V1; future `manager` | `cashier`), `status`, `created_at`, `updated_at`. Unique `(business_id, user_id)`.
- `business_settings`: `business_id` (PK/FK), `currency_code` (default `LKR`), `timezone` (default `Asia/Colombo`), `language` (`en` | `si` | `ta`), `invoice_prefix`, `receipt_footer`, `near_expiry_days` (default `30`), `allow_expired_sale` (default `false`), `tax_enabled` (`boolean`, default `false`), `tax_label` (default `'VAT'`), `default_tax_rate` (`NUMERIC(6,4)`, default `0`), `tax_mode` (`'none'` | `'inclusive'` | `'exclusive'`), `updated_at`.

### Group B — Subscription & Entitlements
- `subscription_plans`: `id`, `code` (`standard_monthly`), `name`, `price_amount` (`10.00`), `currency_code` (`USD`), `billing_interval` (`month`), `trial_days` / `trial_months` (`6`), `is_active`.
- `subscriptions`: `id`, `business_id` (FK), `plan_id` (FK), `status` (`trialing` | `active` | `past_due` | `expired` | `cancelled`), `trial_start_at`, `trial_end_at`, `current_period_start`, `current_period_end`, `renewal_date`, `expired_at`, `cancelled_at`, `payment_status` (`none` | `pending` | `paid` | `failed`), `created_at`, `updated_at`.
- `subscription_payments`: `id`, `subscription_id` (FK), `business_id` (FK), `provider` (abstraction key, e.g. `manual_pending` / future gateway), `provider_reference`, `amount`, `currency_code`, `status` (`pending` | `verified` | `failed` | `refunded`), `verified_at`, `metadata` (jsonb), `created_at`. *(Never marked `verified` without real provider verification).*
- `feature_entitlements`: `id`, `business_id` (FK), `subscription_id` (FK), `feature_key` (`employee_management` | `multi_branch` | `advanced_barcode` | `advanced_hardware_printing`), `is_enabled` (`boolean`, default `false` in V1 standard), `source`, `expires_at`, `updated_at`.
- `subscription_events`: `id`, `business_id` (FK), `subscription_id` (FK), `event_type` (e.g., `trial_started`, `reminder_30d_sent`, `reminder_7d_sent`, `reminder_1d_sent`, `expired`, `renewed`), `dedupe_key` (unique partial index to prevent duplicate reminders), `payload` (jsonb), `created_at`.

### Group C — Products & Categories
- `categories`: `id`, `business_id`, `name`, `description`, `is_active`, `created_at`, `updated_at`. Unique `(business_id, lower(name))`.
- `units`: `id`, `business_id`, `name` (e.g., `pcs`, `kg`, `g`, `L`, `ml`, `box`, `strip`), `symbol`, `allow_decimal` (`boolean`), `created_at`.
- `products`: `id`, `business_id`, `category_id` (FK), `unit_id` (FK), `sku`, `primary_barcode` (nullable), `name`, `description`, `cost_price` (`NUMERIC(14,4)`), `selling_price` (`NUMERIC(14,4)`), `default_discount_type` (`none` | `percentage` | `fixed`), `default_discount_value` (`NUMERIC(14,4)`), `tax_rate` (`NUMERIC(6,4)` nullable override), `is_tax_exempt` (`boolean`, default `false`), `min_stock_level` (`NUMERIC(14,4)`), `track_batches` (`boolean`), `status` (`active` | `archived`), `created_at`, `updated_at`. Unique `(business_id, sku)`.
- `product_prices`: `id`, `business_id`, `product_id`, `branch_id`, `batch_id` (nullable FK for future batch-specific pricing), `cost_price`, `selling_price`, `effective_from`, `effective_to`, `is_current`.
- `product_discounts`: `id`, `business_id`, `product_id`, `batch_id` (nullable FK — ensures batch-specific promos don't bleed across all batches), `discount_type` (`percentage` | `fixed`), `discount_value`, `starts_at`, `ends_at`, `is_active`.
- `barcodes`: `id`, `business_id`, `product_id`, `barcode_value`, `is_primary`, `created_at`. Unique `(business_id, barcode_value)`.

### Group D — Inventory & Pharmacy Batches
- `stock_batches`: `id`, `business_id`, `branch_id`, `product_id`, `supplier_id` (nullable FK), `purchase_item_id` (nullable FK), `batch_number`, `manufactured_date` (`date`), `expiry_date` (`date`), `unit_cost` (`NUMERIC(14,4)`), `selling_price` (`NUMERIC(14,4)` nullable override), `quantity_received` (`NUMERIC(14,4)`), `quantity_remaining` (`NUMERIC(14,4)` CHECK `>= 0`), `received_at`, `created_at`.
- `stock_movements` *(Authoritative Ledger)*: `id`, `business_id`, `branch_id`, `product_id`, `batch_id` (nullable FK), `movement_type` (`purchase_receive` | `sale_out` | `return_in` | `adjustment_in` | `adjustment_out` | `opening_stock`), `quantity_delta` (`NUMERIC(14,4)` signed), `unit_cost` (`NUMERIC(14,4)`), `reference_type`, `reference_id`, `reason`, `created_by`, `created_at`. *(Append-only: UPDATE/DELETE blocked by trigger/RLS).*
- `stock_adjustments`: `id`, `business_id`, `branch_id`, `product_id`, `batch_id`, `adjustment_type` (`increase` | `decrease`), `quantity` (`NUMERIC(14,4) > 0`), `reason` (`NOT NULL`), `notes`, `created_by`, `created_at`.
- `inventory_balances`: `business_id`, `branch_id`, `product_id` (composite PK), `quantity_on_hand` (`NUMERIC(14,4) CHECK >= 0`), `updated_at`. *(Maintained solely inside database RPCs/triggers alongside `stock_movements` and `stock_batches`).*

### Group E — Purchases & Suppliers
- `suppliers`: `id`, `business_id`, `name`, `contact_person`, `phone`, `email`, `address`, `notes`, `is_active`, `created_at`, `updated_at`.
- `purchases`: `id`, `business_id`, `branch_id`, `supplier_id`, `reference_number`, `purchase_date`, `status` (`draft` | `confirmed` | `received` | `cancelled`), `subtotal`, `discount_total`, `total_amount`, `notes`, `received_at`, `created_by`, `created_at`, `updated_at`.
- `purchase_items`: `id`, `business_id`, `purchase_id`, `product_id`, `quantity`, `unit_cost`, `line_total`, `batch_number`, `manufactured_date`, `expiry_date`, `selling_price`. *(Stock increases ONLY when `receive_purchase` RPC confirms receiving).*
- `supplier_payments`: `id`, `business_id`, `supplier_id`, `purchase_id` (nullable), `amount`, `payment_method`, `payment_date`, `reference`, `notes`, `created_by`, `created_at`.

### Group F — Customers
- `customers`: `id`, `business_id`, `name`, `phone`, `email`, `address`, `notes`, `is_active`, `created_at`, `updated_at`.
- `customer_transactions`: `id`, `business_id`, `customer_id`, `sale_id` (nullable), `return_id` (nullable), `transaction_type` (`sale` | `payment` | `refund`), `amount`, `created_at`.

### Group G — Sales, Billing & Invoices
- `sales`: `id`, `business_id`, `branch_id`, `customer_id` (nullable), `client_idempotency_key` (UUID, unique per `(business_id, client_idempotency_key)`), `sale_number`, `status` (`completed` | `partially_returned` | `fully_returned`), `gross_subtotal`, `item_discount_total`, `invoice_discount_type`, `invoice_discount_value`, `invoice_discount_amount`, `tax_mode_snapshot`, `tax_total`, `net_total`, `cogs_total`, `amount_paid`, `change_amount`, `sold_at`, `created_by`, `created_at`.
- `sale_items`: `id`, `business_id`, `sale_id`, `product_id`, `batch_id` (FK -> `stock_batches`, nullable only if non-batch, though all received stock sits in batches), `product_name_snapshot`, `sku_snapshot`, `unit_snapshot`, `quantity`, `unit_price_snapshot`, `unit_cost_snapshot`, `product_discount_type`, `product_discount_value`, `product_discount_amount`, `item_discount_type`, `item_discount_value`, `item_discount_amount`, `tax_rate_snapshot`, `line_tax_amount`, `line_net_total`.
- `sale_payments`: `id`, `business_id`, `sale_id`, `payment_method` (`cash` | `card` | `bank_transfer`), `amount`, `reference`, `paid_at`.
- `sale_discounts`: `id`, `business_id`, `sale_id`, `sale_item_id` (nullable), `discount_scope` (`product_default` | `item` | `invoice`), `discount_type`, `input_value`, `applied_amount`, `created_at`.
- `invoice_sequences`: `business_id` (PK), `branch_id`, `prefix`, `last_number` (`bigint`), `updated_at`.
- `invoices`: `id`, `business_id`, `branch_id`, `sale_id` (unique FK), `invoice_number` (unique per `business_id`), `issued_at`, `business_snapshot` (jsonb), `customer_snapshot` (jsonb), `language` (`en` | `si` | `ta`), `created_at`. *(Immutable once issued).*

### Group H — Returns & Refunds
- `sales_returns`: `id`, `business_id`, `branch_id`, `sale_id` (FK), `return_number`, `reason`, `total_refund_amount`, `returned_at`, `created_by`, `created_at`.
- `sales_return_items`: `id`, `business_id`, `sales_return_id`, `sale_item_id` (FK), `product_id`, `batch_id`, `quantity_returned` (`> 0`), `refund_amount`, `restore_to_stock` (`boolean`). *(Validated so sum of returned qty <= original `sale_items.quantity`).*
- `refunds`: `id`, `business_id`, `sales_return_id`, `payment_method`, `amount`, `refunded_at`, `reference`, `created_by`, `created_at`.

### Group I — Expenses
- `expense_categories`: `id`, `business_id`, `name`, `is_active`, `created_at`.
- `expenses`: `id`, `business_id`, `branch_id`, `expense_category_id`, `amount`, `expense_date`, `description`, `attachment_path` (Storage object path), `created_by`, `created_at`, `updated_at`.

### Group J — Audit, Exports & Imports
- `audit_logs`: `id`, `business_id`, `actor_user_id`, `action`, `entity_type`, `entity_id`, `old_values` (jsonb), `new_values` (jsonb), `created_at`.
- `export_jobs`: `id`, `business_id`, `requested_by`, `export_type` (`zip_full` | `excel` | `csv` | `json`), `status` (`processing` | `completed` | `failed`), `file_name`, `record_counts` (jsonb), `error_message`, `created_at`, `completed_at`.
- `import_jobs`: `id`, `business_id`, `requested_by`, `import_type` (`products` | `categories` | `suppliers`), `status` (`validated` | `completed` | `failed`), `total_rows`, `inserted_rows`, `skipped_rows`, `error_summary` (jsonb), `created_at`, `completed_at`.

---

## 3. Discount Order & Atomic Checkout Logic

### Consistent Discount Order (No Double-Applying)
1. Start from `unit_price = product.selling_price` (or batch price override).
2. **Item Discount Rule:** If the cashier applies an **Item-level discount** (`item_discount`), it overrides or explicitly stacks? *(Flagged in `open-decisions.md` — recommended default: Item-level discount starts pre-filled with the Product default discount so editing it replaces rather than double-discounts, while recording both clearly).*
3. Compute `line_after_item_discount = (unit_price * qty) - item_discount_amount` (clamped >= 0).
4. **Invoice Discount:** Applied to `sum(line_after_item_discount)`. Fixed invoice discount cannot exceed `sum(line_after_item_discount)`.
5. `net_total = sum(line_after_item_discount) - invoice_discount_amount`.

### Atomic Checkout & Concurrency Safety (`complete_sale` RPC)
1. Verify `auth.uid()` belongs to `business_id` AND `is_business_subscription_writable(business_id)` is true.
2. Check `client_idempotency_key` in `sales`: if already present, return the existing `sale_id` & `invoice_id` immediately (idempotent replay).
3. Lock `inventory_balances` and candidate `stock_batches` rows using `SELECT ... FOR UPDATE` in deterministic product ID order (prevents deadlocks and race conditions).
4. Filter out expired batches (`expiry_date < current_business_date`) unless explicitly permitted by settings.
5. Allocate quantities via **FEFO** (`ORDER BY expiry_date ASC NULLS LAST, received_at ASC, created_at ASC`).
6. If remaining quantity < requested quantity, raise exception `INSUFFICIENT_STOCK` and roll back the entire transaction.
7. Deduct `stock_batches.quantity_remaining`, update `inventory_balances`, insert `stock_movements`, insert `sales`, `sale_items` (with cost/price/discount snapshots), `sale_payments`, `sale_discounts`, increment `invoice_sequences`, insert `invoices`, and write `audit_logs`.
