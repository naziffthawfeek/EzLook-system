# EzLook — Security & Data Integrity Architecture

**Product:** EzLook (BEONZ Technologies)  
**Scope:** Multi-tenant SaaS security controls, financial integrity, and export authorization.

---

## 1. Authentication & Tenant Isolation

- **Supabase Auth:** Email + password sign-up/login with email verification support and password recovery. Session persisted securely via Supabase Auth SDK.
- **No Trust in Client `business_id`:**
  - All PostgreSQL tables with business data enable `ALTER TABLE ... ENABLE ROW LEVEL SECURITY;`.
  - Policies check membership via `EXISTS (SELECT 1 FROM business_members bm WHERE bm.business_id = table.business_id AND bm.user_id = auth.uid() AND bm.status = 'active')`.
  - RPC functions derive or verify `business_id` against `auth.uid()` before reading or mutating any row.
- **Service Role Protection:** `SUPABASE_SERVICE_ROLE_KEY` is never prefixed with `VITE_` and never bundled into client code. It exists only in Supabase Edge Function secrets when administrative actions (e.g., scheduled trial reminder jobs or payment webhook verification) are required.

---

## 2. Subscription & Feature Enforcement

- **Backend-Generated Trials:** Trial start (`now()`) and trial end (`now() + interval '6 months'`) are set exclusively inside the backend onboarding RPC. Client payloads cannot supply trial dates or subscription statuses.
- **Write Lock on Expiry:** When a subscription transitions to `expired` or `cancelled`, database policies/RPCs block operational mutations (creating sales, purchases, adjustments, products, expenses) while keeping historical `SELECT` access, invoice/report downloads, renewal endpoints, and full data exports working.
- **Premium Entitlements:** Premium capabilities (`employee_management`, `multi_branch`, `advanced_barcode`, `advanced_hardware_printing`) are checked via `feature_entitlements` on the server—never only by hiding UI elements.
- **Payment Integrity:** No payment transaction may be marked `verified`/`paid` by the client. A `PaymentProvider` interface in Edge Functions will validate verified webhooks/callbacks once a gateway is selected.

---

## 3. Financial, Inventory & Audit Integrity

- **Monetary Math:** Fixed-precision `NUMERIC` in PostgreSQL; no floating-point arithmetic in financial totals or profit calculations.
- **Append-Only Ledgers:**
  - `stock_movements` cannot be edited or deleted; adjustments create compensating entries with mandatory `reason`.
  - `sales` and `invoices` are immutable after completion; returns create `sales_returns`, `sales_return_items`, and `refunds` records.
  - `audit_logs` captures critical mutations (product archive/delete, stock adjustments, completed sales, returns, subscription status changes, export runs).
- **Idempotency:** POS checkout sends a client-generated UUID `client_idempotency_key` per checkout attempt, enforced by a unique constraint `(business_id, client_idempotency_key)` to prevent duplicate sales on retries or double-clicks.

---

## 4. Storage, Import & Export Security

- **Private Storage Buckets:** Attachments (receipts/expenses) and temporary import/export artifacts use private Supabase Storage buckets with path-scoped RLS (`{business_id}/...`) and short-lived signed URLs.
- **Upload Validation:** File MIME types, extensions, and max sizes are validated client-side and enforced via Storage bucket rules.
- **Controlled Imports:** Spreadsheet imports validate columns, types, and duplicates in preview mode before inserting valid master records (`products`, `categories`, `suppliers`) and never overwrite historical sales/purchases/ledger entries.
- **Backup & Restore:** Documented `pg_dump` / Supabase Point-in-Time Recovery (PITR) procedures alongside business-level ZIP/JSON/Excel exports.
