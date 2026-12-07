# EzLook — System Architecture

**Product:** EzLook — Smart Retail Management Platform  
**Owner:** BEONZ Technologies  
**Status:** Phase 0 — Architecture & Planning (Pre-Implementation)

---

## 1. Architectural Principles

1. **Multi-Tenant Isolation by Default:** Every business-owned table carries `business_id` (UUID) enforced at the PostgreSQL layer via Row Level Security (RLS). Frontend filtering is never relied upon for security.
2. **Database-Authoritative State:**
   - Inventory quantities are derived from and updated via an append-only `stock_movements` ledger and `stock_batches` / `inventory_balances` inside atomic PostgreSQL RPC transactions (`SECURITY INVOKER` / validated ownership).
   - Monetary totals, discounts, taxes (if configured), and profit figures use `NUMERIC(14, 4)` / `NUMERIC(12, 2)` in PostgreSQL and integer minor units or fixed-decimal math (`decimal.js` / integer cents) in TypeScript—never IEEE-754 floating point.
   - Subscription trial dates, statuses, and feature entitlements are provisioned and enforced exclusively on the backend.
3. **Immutable Financial & Audit History:** Completed sales, invoices, payments, purchases, and stock movements are never deleted or silently overwritten. Corrections occur via returns, refunds, and adjustment records.
4. **Offline-Resilient Exports Regardless of Subscription Status:** Data export (ZIP, ExcelJS, CSV, JSON) and historical invoice/report reads remain accessible even when a subscription is `expired` or `cancelled`.
5. **Modular Feature Boundaries:** Clear separation between presentation UI (`components/`, `pages/`), domain feature modules (`features/`), validation (`schemas/`), server-state queries (`hooks/`), backend data/RPC wrappers (`services/`), financial/inventory pure calculators (`utils/`), and localization (`locales/`).

---

## 2. Technology Stack & Compatibility Assessment

| Layer | Technology | Recommended Version / Approach | Compatibility & Risk Notes |
|---|---|---|---|
| **Frontend Core** | React + TypeScript + Vite | React `18.3.x`, TypeScript `5.6+`, Vite `6.x` | React 18.3 avoids peer-dependency friction with Recharts and ecosystem libs; clean upgrade path to React 19 later. |
| **Styling & UI** | Tailwind CSS + shadcn/ui + Lucide | Tailwind `3.4.x` (or v4 with updated shadcn CLI) + `lucide-react` | `shadcn/ui` components live in source (`src/components/ui/`), ensuring full control over accessible contrast and Apple-inspired minimal styling. |
| **State & Forms** | TanStack Query + React Hook Form + Zod | `@tanstack/react-query` v5, `react-hook-form` v7, `zod` v3 | Shared Zod schemas validate both client forms and Edge Function / RPC payloads. |
| **Analytics** | Recharts | `recharts` v2.15+ | Requires explicit container sizing (`ResponsiveContainer`); works cleanly with React 18. |
| **i18n** | i18next + react-i18next | `i18next` v24+, `react-i18next` v15+ | Supports `en`, `si` (Sinhala), `ta` (Tamil). Needs Unicode-capable fonts (`Noto Sans`, `Noto Sans Sinhala`, `Noto Sans Tamil`) loaded for UI and print views. |
| **Exports & Imports** | ExcelJS + JSZip | `exceljs` v4.4+, `jszip` v3.10+ | **Important Vite compatibility note:** `exceljs` references Node stream/buffer globals if imported naively; use `exceljs/dist/exceljs.min.js` or configure Vite browser bundle resolution + Web Worker offloading for large exports. |
| **Dates** | date-fns + date-fns-tz | `date-fns` v4 (or v3) + timezone helper | Store all DB timestamps in UTC (`timestamptz`) and format using the business's configured IANA timezone (default `Asia/Colombo`). |
| **Backend** | Supabase (PostgreSQL, Auth, Storage, Edge Functions) | Managed Supabase Cloud + Supabase CLI | Service-role key strictly restricted to Supabase Edge Functions; browser uses anon/publishable key + user JWT only. |
| **Hosting & CI/CD** | Vercel + GitHub | Vercel SPA rewrite + GitHub Actions | SPA routing needs `vercel.json` fallback to `/index.html`. |

### Critical Technical Watchouts

1. **Sinhala & Tamil PDF Generation:** Client-side canvas/PDF libraries (e.g., `jsPDF` with custom fonts) frequently break complex Indic/Sinhala/Tamil ligatures and vowel signs (`kombuva`, conjuncts). **Recommended V1 approach:** Browser-native print stylesheets (`@media print`) with embedded Google/local `Noto Sans Sinhala` and `Noto Sans Tamil` fonts ("Print / Save as PDF"), plus HTML/print templates for 80mm thermal receipts and A4 invoices.
2. **Large Export Memory Limits:** Edge Functions have memory/CPU ceilings (~150 MB–256 MB). Generate workbooks and ZIP archives either in a browser Web Worker from paginated RPC fetches (with an Edge Function logging and authorizing the export job) or via streamed Edge Function chunks for medium datasets, writing export audit logs in PostgreSQL.
3. **Current Environment Gaps:** Node.js, npm, Supabase CLI, and Docker are not yet installed in the local Windows environment, and the current workspace directory (`Beonz-Website`) contains an existing static BEONZ corporate website repository.

---

## 3. High-Level System Architecture

```mermaid
flowchart TB
    subgraph Client["Browser Client (React + Vite + TypeScript)"]
        UI["Pages & Feature Modules\n(POS, Inventory, Purchases, Reports, Settings)"]
        I18N["i18next (EN / SI / TA)"]
        TQ["TanStack Query Cache"]
        CALC["Pure Financial & Discount Calculators\n(Preview Only — Server Authoritative)"]
        EXP["Export Worker (ExcelJS + JSZip + CSV/JSON)"]
        SUPA_JS["Supabase JS Client (Anon Key + User JWT)"]
    end

    subgraph Vercel["Vercel Edge / Static Hosting"]
        SPA["Static Vite Bundle + SPA Rewrites"]
    end

    subgraph Supabase["Supabase Platform"]
        AUTH["Supabase Auth (Email/Password, Recovery, JWT)"]
        PG["PostgreSQL + Row Level Security (RLS)"]
        RPC["PostgreSQL RPCs\n(onboard_business, receive_purchase, complete_sale, process_return)"]
        EF["Supabase Edge Functions\n(Subscription Checks, Export Auth/Audit, Payment Abstraction, Reminders)"]
        STG["Supabase Storage\n(Product Images, Expense Attachments, Import Temp Files)"]
    end

    SPA --> Client
    UI --> TQ --> SUPA_JS
    UI --> I18N
    UI --> CALC
    UI --> EXP
    SUPA_JS -->|HTTPS + JWT| AUTH
    SUPA_JS -->|PostgREST + RLS| PG
    SUPA_JS -->|RPC Calls| RPC
    SUPA_JS -->|Authenticated Invoke| EF
    SUPA_JS -->|Signed URLs + RLS| STG
    EF -->|Service Role where justified| PG
    RPC --> PG
```

---

## 4. Proposed Project Structure

```text
ezlook/
├── .github/
│   └── workflows/               # CI: typecheck, lint, unit & integration tests
├── docs/
│   ├── requirements/
│   ├── architecture/
│   ├── database/
│   ├── security/
│   └── development/
├── public/
│   └── fonts/                   # Optional self-hosted Noto Sans / Sinhala / Tamil
├── src/
│   ├── app/                     # App shell, router, query client, theme & auth providers
│   ├── components/
│   │   ├── ui/                  # shadcn/ui primitives
│   │   ├── common/              # Data tables, empty states, currency/date formatters, print layouts
│   │   └── brand/               # EzLook & BEONZ Technologies branding components
│   ├── layouts/                 # AuthLayout, AppShellLayout, PosLayout, ReadOnlyExpiredBanner
│   ├── pages/                   # Route-level page components
│   ├── features/
│   │   ├── auth/
│   │   ├── onboarding/
│   │   ├── dashboard/
│   │   ├── products/
│   │   ├── categories/
│   │   ├── inventory/
│   │   ├── purchases/
│   │   ├── pos/
│   │   ├── sales/
│   │   ├── invoices/
│   │   ├── customers/
│   │   ├── suppliers/
│   │   ├── returns/
│   │   ├── expenses/
│   │   ├── reports/
│   │   ├── subscriptions/
│   │   ├── exports/
│   │   └── settings/
│   ├── hooks/                   # Shared React hooks (useAuth, useBusiness, useEntitlements, useLocale)
│   ├── lib/                     # Supabase client, i18next setup, queryClient, decimal helpers
│   ├── services/                # Typed Supabase queries, RPC wrappers, Edge Function callers
│   ├── schemas/                 # Zod validation schemas shared across forms & services
│   ├── types/                   # Generated Supabase DB types + domain types
│   ├── locales/
│   │   ├── en/
│   │   ├── si/
│   │   └── ta/
│   └── utils/                   # Currency formatting, timezone conversion, discount math, CSV helpers
├── supabase/
│   ├── config.toml
│   ├── migrations/              # Ordered SQL migrations (schema, RLS, functions, triggers)
│   ├── functions/               # Edge Functions (Deno/TypeScript)
│   └── seed/                    # Reference plans & unit seeds (no fake production records)
├── tests/
│   ├── unit/                    # Discount engine, profit math, validation, formatting
│   ├── integration/             # RLS isolation, atomic checkout, stock ledger, returns, exports
│   └── e2e/                     # Critical user journeys
├── .env.example
├── index.html
├── package.json
├── tailwind.config.ts
├── tsconfig.json
├── vercel.json
└── vite.config.ts
```

---

## 5. Multi-Tenant & Subscription Enforcement Model

- **V1 Single-Owner / Single-Branch UX, Multi-Ready Schema:**
  - Registration creates `auth.users` -> Onboarding RPC (`create_business_with_trial`) atomically creates `user_profiles`, `businesses`, primary `branches` row (`is_default = true`), `business_members` (`role = 'owner'`), `business_settings`, and `subscriptions` (`status = 'trialing'`, `trial_start_at = now()`, `trial_end_at = now() + interval '6 months'`).
  - Future multi-branch and employee/cashier entitlements (`feature_entitlements`) plug directly into `business_members` and `branches` without schema rewrites.
- **Backend Enforcement:**
  - Helper SQL functions: `current_user_has_business_access(p_business_id uuid)`, `is_business_subscription_writable(p_business_id uuid)`, and `has_business_entitlement(p_business_id uuid, p_feature_key text)`.
  - Write RLS policies and mutating RPCs require active/trialing subscription (`is_business_subscription_writable`) for operational writes (POS sales, purchases, stock adjustments, product edits, expenses), while **allowing** `SELECT` queries, historical invoice/report views, subscription renewal actions, and `export_jobs` / data export RPCs even when `status IN ('expired', 'cancelled')`.
