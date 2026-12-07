# EzLook — Confirmed Business & Technical Decisions (V1)

All key decisions below were confirmed before Phase 1 implementation:

---

## 1. Repository & Workspace Separation
- **Confirmed:** Dedicated workspace and GitHub repository at `C:\Users\Naziff Thawfeek\Desktop\EzLook`, completely separate from `Beonz-Website`.

## 2. Official Brand Logo & Color Direction
- **Confirmed:** Use the provided **EzLook — Smart Retail Management Platform (A product of BEONZ Technologies)** logo asset and brand palette:
  - Primary Navy: `#0A2458`
  - Royal Blue Accent: `#0052FF`
  - Growth Green Accent: `#22B14C`
  - Clean neutral surfaces with restrained shadows and accessible contrast.

## 3. Product Default Discount vs. Item-Level Discount
- **Confirmed:** When adding a product to the POS cart, the line item's discount pre-fills from `product.default_discount`. If the cashier edits the item discount at checkout, it **replaces** the pre-filled default for that line (never double-applied). Invoice-level discount applies once on top of the post-item-discount subtotal.

## 4. Configurable Optional Tax / VAT / SSCL in V1
- **Confirmed:** Support configurable optional Tax/VAT per business and per product in V1:
  - `business_settings` stores `tax_enabled` (`boolean`, default `false`), `tax_label` (e.g., `VAT`), `default_tax_rate` (`NUMERIC(6,4)`), and `tax_mode` (`none` | `inclusive` | `exclusive`).
  - `products` stores optional `tax_rate` (`NUMERIC(6,4)` nullable override) and `is_tax_exempt` (`boolean`).
  - `sales` and `sale_items` record full tax rate and tax amount snapshots (`tax_total`, `line_tax_amount`) for accurate financial reporting and immutable invoices.

## 5. Customer Credit / Partial Payments
- **Confirmed:** V1 requires **full payment** at POS checkout (`amount_paid >= net_total`, supporting Cash, Card, Bank Transfer, and split/recorded payment types). Outstanding credit / pay-later balances are deferred past V1.

## 6. Default Near-Expiry Alert Window
- **Default:** `30 days` default near-expiry threshold (configurable per business in `business_settings`).

## 7. Invoice & Receipt Numbering
- **Default:** Sequential continuous numbering per business (`INV-000001`, `SAL-000001`, `RET-000001`, `PUR-000001`) with configurable prefix in `business_settings`.

## 8. Trial Expiry Reminders (30d / 7d / 1d)
- **Confirmed:** In-app notification center + banner alerts in V1, backed by deduplicated `subscription_events` records (email-ready structure for future SMTP/Resend integration).

## 9. Payment Gateway Selection
- **Status:** Intentionally unselected. V1 provides a `PaymentProvider` backend abstraction and manual/pending verification scaffolding without fabricating verified payments.
