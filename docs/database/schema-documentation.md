# EzLook — Phase 2 Database Schema & Relationship Documentation

This document details the PostgreSQL migrations implemented in `supabase/migrations/` (`202612070001` through `202612070007`) and explains how table relationships, security policies, and transactional RPCs work together.

---

## 1. Migration Execution Order

| File | Responsibility |
|---|---|
| `202612070001_extensions_and_types.sql` | Enables `pgcrypto`, defines domain enums (`business_type`, `subscription_status`, `entitlement_key`, `discount_type`, `tax_mode`, `stock_movement_type`, etc.), and creates `set_updated_at()`. |
| `202612070002_business_and_subscriptions.sql` | Creates `user_profiles`, `businesses`, `branches`, `business_members`, `business_settings`, `subscription_plans`, `subscriptions`, `subscription_payments`, `feature_entitlements`, and `subscription_events`. |
| `202612070003_catalog_and_inventory.sql` | Creates `categories`, `units`, `products`, `barcodes`, `suppliers`, `purchases`, `purchase_items`, `supplier_payments`, `stock_batches`, `product_prices`, `product_discounts`, `stock_movements` (immutable ledger), `stock_adjustments`, and `inventory_balances`. |
| `202612070004_sales_returns_expenses_audit.sql` | Creates `customers`, `sales`, `sale_items`, `sale_payments`, `sale_discounts`, `invoice_sequences`, `invoices` (immutable), `sales_returns`, `sales_return_items`, `refunds`, `customer_transactions`, `expense_categories`, `expenses`, `audit_logs`, `export_jobs`, and `import_jobs`. |
| `202612070005_rls_and_security_helpers.sql` | Enables RLS across all 40 tables, defines `is_business_member`, `is_business_owner`, `effective_subscription_status`, `is_business_writable`, `has_business_entitlement`, and applies tenant-isolated + subscription-aware policies. |
| `202612070006_transactional_rpcs.sql` | Implements `create_business_with_trial`, `receive_purchase`, `adjust_stock`, `complete_sale`, `process_sales_return`, `safe_delete_product`, `sync_trial_reminders`, and `mark_subscription_event_read`. |
| `202612070007_storage_and_seed.sql` | Creates private `business-attachments` Storage bucket with `{business_id}/...` RLS policies and upserts the `standard_monthly` plan (`USD 10/month`, `6-month` trial). |

---

## 2. How Core Relationships Work

1. **Tenant Root (`businesses`) & V1 Single-Branch Model:**
   - Every business-owned table carries `business_id REFERENCES public.businesses(id)`.
   - Onboarding via `create_business_with_trial` atomically creates 1 `user_profiles`, 1 `businesses`, 1 default `branches` (`MAIN`), 1 `business_members` (`role = 'owner'`), 1 `business_settings` (defaulting `LK` -> `LKR` & `Asia/Colombo`), 1 `invoice_sequences`, starter `units` & `expense_categories`, 1 `subscriptions` (`status = 'trialing'`, `trial_end_at = now() + 6 months`), and 4 `feature_entitlements` (all `false` by default).
   - Future multi-branch or employee/cashier features attach to `branches` and `business_members` without breaking existing foreign keys.

2. **Inventory Ledger & Pharmacy Batch Flow:**
   - `purchases` + `purchase_items` hold draft/confirmed orders without altering stock.
   - Calling `receive_purchase(purchase_id)` creates `stock_batches` (recording `batch_number`, `manufactured_date`, `expiry_date`, `unit_cost`, `quantity_received`, `quantity_remaining`), writes `purchase_receive` entries to the append-only `stock_movements` ledger, and updates `inventory_balances`.
   - `stock_movements`, `sale_items`, `sale_payments`, `invoices`, and `audit_logs` are protected by `prevent_ledger_mutation()` triggers so historical entries cannot be updated or deleted.

3. **POS Checkout, FEFO & Discount/Tax Snapshots:**
   - `complete_sale` checks `client_idempotency_key` first to prevent duplicate sales on retries.
   - It locks `inventory_balances` and candidate `stock_batches` (`FOR UPDATE`), excludes expired batches unless `allow_expired_sale = true`, and allocates stock by **FEFO** (`expiry_date ASC NULLS LAST, received_at ASC`).
   - Product default discount pre-fills the line discount unless overridden at checkout (never stacked). Invoice discount applies once on the post-item-discount subtotal. Optional Tax/VAT (`none`, `inclusive`, `exclusive`) is snapshotted per line and invoice.

4. **Returns & Historical Preservation:**
   - `process_sales_return` never deletes a sale; it validates returned quantities against `sale_items.quantity - previous_returns`, inserts `sales_returns`, `sales_return_items`, and `refunds`, restores `stock_batches.quantity_remaining` & `inventory_balances` (when `restore_to_stock = true`), logs `return_in` to `stock_movements`, and updates `sales.status`.

5. **Subscription Expiry & Export Guarantee:**
   - `effective_subscription_status(business_id)` computes real-time expiry against `trial_end_at` / `current_period_end` / `expiry_date`.
   - When expired, `is_business_writable()` returns `false`, blocking all operational writes at the RLS & RPC layer, while `SELECT` policies and `export_jobs` remain open for read-only historical access and full ZIP/Excel/CSV/JSON exports.
