# EzLook — Smart Retail Management Platform

**A product of BEONZ Technologies**

EzLook is a multi-tenant, cloud-based smart retail management and POS platform designed for grocery shops, pharmacies, small supermarkets, and general retail businesses.

---

## Tech Stack

- **Frontend:** React 18, TypeScript, Vite, Tailwind CSS, shadcn/ui, Lucide Icons
- **State & Forms:** TanStack Query, React Hook Form, Zod
- **Analytics & Exports:** Recharts, ExcelJS, JSZip, date-fns
- **Localization:** i18next (English, Sinhala, Tamil)
- **Backend:** Supabase (PostgreSQL, RLS, Auth, Storage, Edge Functions, RPC)
- **Hosting:** Vercel + GitHub

---

## Documentation

- [System Architecture](docs/architecture/system-architecture.md)
- [Database ERD & Schema Plan](docs/database/erd-and-schema-plan.md)
- [Security & Compliance](docs/security/security-and-compliance.md)
- [V1 Implementation Roadmap & Setup](docs/development/roadmap-and-setup.md)
- [Confirmed Decisions](docs/requirements/open-decisions.md)

---

## Local Setup

1. Copy `.env.example` to `.env.local` and add your Supabase project URL and anon key:
   ```bash
   cp .env.example .env.local
   ```
2. Install dependencies:
   ```bash
   npm install
   ```
3. Start development server:
   ```bash
   npm run dev
   ```
4. Run checks:
   ```bash
   npm run typecheck
   npm run lint
   npm run test
   npm run build
   ```
