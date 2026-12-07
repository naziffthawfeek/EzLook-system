export type BusinessType = 'grocery' | 'pharmacy' | 'supermarket' | 'general_retail';
export type SupportedLanguage = 'en' | 'si' | 'ta';
export type MemberRole = 'owner' | 'manager' | 'cashier';
export type MemberStatus = 'active' | 'invited' | 'disabled';
export type SubscriptionStatus = 'trialing' | 'active' | 'past_due' | 'expired' | 'cancelled';
export type PaymentStatus = 'none' | 'pending' | 'paid' | 'failed' | 'refunded';
export type EntitlementKey =
  | 'employee_management'
  | 'multi_branch'
  | 'advanced_barcode'
  | 'advanced_hardware_printing';
export type DiscountType = 'none' | 'percentage' | 'fixed';
export type TaxMode = 'none' | 'inclusive' | 'exclusive';
export type ProductStatus = 'active' | 'archived';
export type StockMovementType =
  | 'opening_stock'
  | 'purchase_receive'
  | 'sale_out'
  | 'return_in'
  | 'adjustment_in'
  | 'adjustment_out';
export type PurchaseStatus = 'draft' | 'confirmed' | 'received' | 'cancelled';
export type SaleStatus = 'completed' | 'partially_returned' | 'fully_returned';
export type SalePaymentMethod = 'cash' | 'card' | 'bank_transfer';
export type ExportType = 'zip_full' | 'excel' | 'csv' | 'json';
export type ImportType = 'products' | 'categories' | 'suppliers';
export type JobStatus = 'pending' | 'processing' | 'completed' | 'failed';

export interface UserProfile {
  id: string;
  full_name: string;
  email: string;
  phone: string | null;
  preferred_language: SupportedLanguage;
  created_at: string;
  updated_at: string;
}

export interface Business {
  id: string;
  owner_user_id: string;
  name: string;
  business_type: BusinessType;
  country_code: string;
  email: string;
  phone: string;
  address: string;
  is_active: boolean;
  created_at: string;
  updated_at: string;
}

export interface Branch {
  id: string;
  business_id: string;
  name: string;
  code: string;
  address: string;
  phone: string | null;
  is_default: boolean;
  is_active: boolean;
  created_at: string;
  updated_at: string;
}

export interface BusinessMember {
  id: string;
  business_id: string;
  user_id: string;
  branch_id: string | null;
  role: MemberRole;
  status: MemberStatus;
  created_at: string;
  updated_at: string;
}

export interface BusinessSettings {
  business_id: string;
  currency_code: string;
  timezone: string;
  language: SupportedLanguage;
  invoice_prefix: string;
  sale_prefix: string;
  purchase_prefix: string;
  return_prefix: string;
  receipt_footer: string;
  near_expiry_days: number;
  allow_expired_sale: boolean;
  tax_enabled: boolean;
  tax_label: string;
  default_tax_rate: number;
  tax_mode: TaxMode;
  updated_at: string;
}

export interface SubscriptionPlan {
  id: string;
  code: string;
  name: string;
  description: string;
  price_amount: number;
  currency_code: string;
  billing_interval: 'month' | 'year';
  trial_months: number;
  is_active: boolean;
}

export interface Subscription {
  id: string;
  business_id: string;
  plan_id: string;
  status: SubscriptionStatus;
  payment_status: PaymentStatus;
  trial_start_at: string;
  trial_end_at: string;
  subscription_start_at: string | null;
  current_period_start: string | null;
  current_period_end: string | null;
  renewal_date: string | null;
  expiry_date: string;
  cancelled_at: string | null;
  created_at: string;
  updated_at: string;
}

export interface FeatureEntitlement {
  id: string;
  business_id: string;
  subscription_id: string;
  feature_key: EntitlementKey;
  is_enabled: boolean;
  source: string;
  expires_at: string | null;
}

export interface SubscriptionEvent {
  id: string;
  business_id: string;
  subscription_id: string;
  event_type: string;
  dedupe_key: string | null;
  is_read: boolean;
  payload: Record<string, unknown>;
  created_at: string;
}

export interface Category {
  id: string;
  business_id: string;
  name: string;
  description: string;
  is_active: boolean;
  created_at: string;
  updated_at: string;
}

export interface Unit {
  id: string;
  business_id: string;
  name: string;
  symbol: string;
  allow_decimal: boolean;
  created_at: string;
  updated_at: string;
}

export interface Product {
  id: string;
  business_id: string;
  category_id: string | null;
  unit_id: string;
  sku: string;
  primary_barcode: string | null;
  name: string;
  description: string;
  cost_price: number;
  selling_price: number;
  default_discount_type: DiscountType;
  default_discount_value: number;
  tax_rate: number | null;
  is_tax_exempt: boolean;
  min_stock_level: number;
  track_batches: boolean;
  status: ProductStatus;
  created_at: string;
  updated_at: string;
}

export interface StockBatch {
  id: string;
  business_id: string;
  branch_id: string;
  product_id: string;
  supplier_id: string | null;
  purchase_item_id: string | null;
  batch_number: string;
  manufactured_date: string | null;
  expiry_date: string | null;
  unit_cost: number;
  selling_price: number | null;
  quantity_received: number;
  quantity_remaining: number;
  received_at: string;
  created_at: string;
}

export interface StockMovement {
  id: string;
  business_id: string;
  branch_id: string;
  product_id: string;
  batch_id: string | null;
  movement_type: StockMovementType;
  quantity_delta: number;
  unit_cost: number;
  reference_type: string;
  reference_id: string | null;
  reason: string | null;
  created_by: string;
  created_at: string;
}

export interface InventoryBalance {
  business_id: string;
  branch_id: string;
  product_id: string;
  quantity_on_hand: number;
  updated_at: string;
}

export interface Supplier {
  id: string;
  business_id: string;
  name: string;
  contact_person: string | null;
  phone: string | null;
  email: string | null;
  address: string;
  notes: string;
  is_active: boolean;
  created_at: string;
  updated_at: string;
}

export interface Customer {
  id: string;
  business_id: string;
  name: string;
  phone: string | null;
  email: string | null;
  address: string;
  notes: string;
  is_active: boolean;
  created_at: string;
  updated_at: string;
}
