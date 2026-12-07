# EzLook — V1 Implementation Roadmap & Setup Guide

---

## 1. V1 Phased Implementation Roadmap

### Phase 0 — Architecture & Planning *(Current Phase)*
- Inspect environment & repository.
- Confirm stack & compatibility.
- Design multi-tenant architecture, ERD, security rules, and open business decisions.
- Create initial documentation (`docs/`).
- **Gate:** User approval on repo separation, branding, and open business decisions.

### Phase 1 — Project Foundation
- Initialize dedicated EzLook repository (or approved workspace).
- Scaffold React + TypeScript + Vite + Tailwind CSS + shadcn/ui + Lucide.
- Install TanStack Query, React Hook Form, Zod, Recharts, i18next, ExcelJS, JSZip, date-fns, Supabase JS.
- Configure Supabase CLI (`supabase/`), `.env.example`, ESLint/TypeScript strict config, Vercel `vercel.json`, and GitHub CI workflow.

### Phase 2 — Database Foundation
- Write ordered SQL migrations in `supabase/migrations/`:
  1. Extensions, enums, helper timestamp triggers.
  2. Business & identity tables (`user_profiles`, `businesses`, `branches`, `business_members`, `business_settings`).
  3. Subscription & entitlements (`subscription_plans`, `subscriptions`, `subscription_payments`, `feature_entitlements`, `subscription_events`).
  4. Products & pricing (`categories`, `units`, `products`, `product_prices`, `product_discounts`, `barcodes`).
  5. Inventory & pharmacy batches (`stock_batches`, `stock_movements`, `stock_adjustments`, `inventory_balances`).
  6. Purchases, customers, sales, returns, expenses, audit/export/import tables.
  7. RLS policies & security helper functions.
  8. Transactional RPCs (`create_business_with_trial`, `receive_purchase`, `adjust_stock`, `complete_sale`, `process_sales_return`).
- Seed `subscription_plans` and test business isolation between two test tenants.

### Phase 3 — Authentication & Onboarding
- Build Login, Register, Forgot/Reset Password, ProtectedRoute, AuthProvider.
- Build Onboarding wizard (Business name, owner name, phone, business type, country, address, language, currency, timezone; auto-defaulting Sri Lanka -> `LKR` & `Asia/Colombo`).
- Build Business Settings page & persistent language switcher (`en` / `si` / `ta`).

### Phase 4 — Core Business Modules (Inventory First)
- Categories & Units CRUD.
- Products CRUD (SKU, barcode, pricing, default discount, min stock, archive/safe delete).
- Suppliers CRUD & Purchases / Stock Receiving (batch number, mfg date, expiry date, cost per batch).
- Inventory ledger view, batch tracking, expiry/near-expiry alerts, manual stock adjustments with mandatory reason.
- Live Dashboard connected to real PostgreSQL queries/views.

### Phase 5 — POS & Billing
- High-speed POS UI (keyboard shortcuts, barcode input, category tabs, touch-friendly cart).
- Discount engine (product default, item level, invoice level) with pure tested calculators + server verification.
- Atomic checkout with `client_idempotency_key`, FEFO batch allocation, and expired-stock guard.
- Payment recording (cash, card, bank transfer) + change calculation.
- Printable A4 Invoices & 80mm Receipts (EN/SI/TA Unicode support) + Sales History.

### Phase 6 — Business Management & Analytics
- Customers CRUD + customer purchase history.
- Sales Returns & Refunds (partial/full returns, stock restoration, reversal records).
- Expense Categories & Expenses (with Storage attachments).
- Reports & Analytics (Gross sales, discounts, returns, net sales, COGS, gross profit, operating expenses; low stock & expiring stock reports; Recharts visualizations).

### Phase 7 — Data Export & Excel Import
- Full Business Backup ZIP (`Products_and_Inventory.xlsx`, `Sales_and_Invoices.xlsx`, `Purchases_and_Suppliers.xlsx`, `Customers.xlsx`, `Expenses_and_Profit.xlsx`, `Business_Settings.xlsx`, `csv/`, `json/`, `attachments/`, `invoices/`, `README.txt`).
- Editable ExcelJS workbooks with formulas, filters, currency/date formats.
- Controlled Excel Import (upload -> column & type validation -> duplicate check -> preview -> confirm -> summary).
- Verify exports work identically when subscription status is `expired`.

### Phase 8 — Subscriptions & Complete Localization
- Trial countdown & expiry banners, read-only lock UI + backend enforcement verification.
- Entitlement checks for premium modules (`employee_management`, `multi_branch`, `advanced_barcode`, `advanced_hardware_printing`).
- Payment provider abstraction & renewal request foundation + 30d/7d/1d reminder dedupe logic.
- Full translation audit across English, Sinhala, and Tamil (`en`, `si`, `ta`).

### Phase 9 — Testing & Production Deployment
- Unit, integration (RLS + concurrent checkout + FEFO + returns + profit), and export/import tests.
- Responsive UI verification (desktop, tablet, mobile).
- Production Supabase security review, Vercel environment setup, and deployment checklist.

---

## 2. Environment & Setup Requirements

### A. Local Development Tools Required (Currently Missing on This Machine)
1. **Node.js LTS (v20.x or v22.x)** — includes `npm` and `npx`.
2. **Git** — *(Already installed: `2.56.1.windows.2`)*.
3. **Supabase CLI** — install via `npm install -g supabase` or `scoop` once Node/Scoop is available.
4. **Docker Desktop** *(Optional, recommended if running local Supabase stack for automated RLS/RPC testing)*.
5. **GitHub CLI (`gh`)** *(Optional, for convenient repository setup)*.

### B. Supabase Setup Steps
1. Create a Supabase project (e.g., `ezlook-dev` and later `ezlook-prod`) in the Singapore (`ap-southeast-1`) or Mumbai (`ap-south-1`) region for low latency to Sri Lanka.
2. Collect from **Project Settings -> API**:
   - `VITE_SUPABASE_URL`
   - `VITE_SUPABASE_ANON_KEY` (publishable key — safe for browser)
   - `SUPABASE_SERVICE_ROLE_KEY` (Edge Functions / CI secrets **only** — never in `VITE_*`)
3. Link local project via `supabase login` and `supabase link --project-ref <ref>`.
4. Configure Auth URLs (Site URL + Redirect URLs for localhost and Vercel domain) and Storage private buckets (`business-attachments`).

### C. GitHub & Vercel Setup Steps
1. Create a dedicated private/public GitHub repository for EzLook (separate from `Beonz-Website`).
2. Add GitHub Actions secrets for CI tests if running against a test Supabase branch/instance.
3. Connect the GitHub repository to **Vercel**:
   - Framework Preset: `Vite`
   - Build Command: `npm run build`
   - Output Directory: `dist`
   - Environment Variables: `VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY`
