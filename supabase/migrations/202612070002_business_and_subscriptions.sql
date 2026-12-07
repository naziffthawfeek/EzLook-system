-- EzLook Migration 0002: Business, Identity, and Subscription Tables

-- 1. User Profiles
CREATE TABLE public.user_profiles (
  id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  full_name text NOT NULL,
  email text NOT NULL,
  phone text,
  preferred_language public.supported_language NOT NULL DEFAULT 'en',
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  updated_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

CREATE TRIGGER trg_user_profiles_updated_at
  BEFORE UPDATE ON public.user_profiles
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 2. Businesses
CREATE TABLE public.businesses (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_user_id uuid NOT NULL REFERENCES public.user_profiles(id) ON DELETE RESTRICT,
  name text NOT NULL CHECK (char_length(trim(name)) >= 2),
  business_type public.business_type NOT NULL DEFAULT 'general_retail',
  country_code text NOT NULL DEFAULT 'LK' CHECK (char_length(trim(country_code)) = 2),
  email text NOT NULL,
  phone text NOT NULL,
  address text NOT NULL DEFAULT '',
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  updated_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

CREATE INDEX idx_businesses_owner_user_id ON public.businesses(owner_user_id);

CREATE TRIGGER trg_businesses_updated_at
  BEFORE UPDATE ON public.businesses
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 3. Branches (V1 provisions one default branch per business; multi-branch ready)
CREATE TABLE public.branches (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  name text NOT NULL DEFAULT 'Main Branch',
  code text NOT NULL DEFAULT 'MAIN',
  address text NOT NULL DEFAULT '',
  phone text,
  is_default boolean NOT NULL DEFAULT false,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  updated_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  UNIQUE (business_id, code)
);

CREATE UNIQUE INDEX uq_branches_default_per_business
  ON public.branches(business_id) WHERE is_default = true;
CREATE INDEX idx_branches_business_id ON public.branches(business_id);

CREATE TRIGGER trg_branches_updated_at
  BEFORE UPDATE ON public.branches
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 4. Business Members
CREATE TABLE public.business_members (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
  branch_id uuid REFERENCES public.branches(id) ON DELETE SET NULL,
  role public.member_role NOT NULL DEFAULT 'owner',
  status public.member_status NOT NULL DEFAULT 'active',
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  updated_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  UNIQUE (business_id, user_id)
);

CREATE INDEX idx_business_members_user_id ON public.business_members(user_id);
CREATE INDEX idx_business_members_business_id ON public.business_members(business_id);

CREATE TRIGGER trg_business_members_updated_at
  BEFORE UPDATE ON public.business_members
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 5. Business Settings
CREATE TABLE public.business_settings (
  business_id uuid PRIMARY KEY REFERENCES public.businesses(id) ON DELETE CASCADE,
  currency_code text NOT NULL DEFAULT 'LKR' CHECK (char_length(trim(currency_code)) = 3),
  timezone text NOT NULL DEFAULT 'Asia/Colombo',
  language public.supported_language NOT NULL DEFAULT 'en',
  invoice_prefix text NOT NULL DEFAULT 'INV',
  sale_prefix text NOT NULL DEFAULT 'SAL',
  purchase_prefix text NOT NULL DEFAULT 'PUR',
  return_prefix text NOT NULL DEFAULT 'RET',
  receipt_footer text NOT NULL DEFAULT 'Thank you for your business!',
  near_expiry_days integer NOT NULL DEFAULT 30 CHECK (near_expiry_days BETWEEN 1 AND 365),
  allow_expired_sale boolean NOT NULL DEFAULT false,
  tax_enabled boolean NOT NULL DEFAULT false,
  tax_label text NOT NULL DEFAULT 'VAT',
  default_tax_rate numeric(6, 4) NOT NULL DEFAULT 0 CHECK (default_tax_rate >= 0 AND default_tax_rate <= 100),
  tax_mode public.tax_mode NOT NULL DEFAULT 'none',
  updated_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

CREATE TRIGGER trg_business_settings_updated_at
  BEFORE UPDATE ON public.business_settings
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 6. Subscription Plans
CREATE TABLE public.subscription_plans (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL UNIQUE,
  name text NOT NULL,
  description text NOT NULL DEFAULT '',
  price_amount numeric(12, 2) NOT NULL CHECK (price_amount >= 0),
  currency_code text NOT NULL DEFAULT 'USD' CHECK (char_length(trim(currency_code)) = 3),
  billing_interval text NOT NULL DEFAULT 'month' CHECK (billing_interval IN ('month', 'year')),
  trial_months integer NOT NULL DEFAULT 6 CHECK (trial_months >= 0),
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  updated_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

CREATE TRIGGER trg_subscription_plans_updated_at
  BEFORE UPDATE ON public.subscription_plans
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 7. Subscriptions (1 active/latest record per business in V1)
CREATE TABLE public.subscriptions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL UNIQUE REFERENCES public.businesses(id) ON DELETE CASCADE,
  plan_id uuid NOT NULL REFERENCES public.subscription_plans(id) ON DELETE RESTRICT,
  status public.subscription_status NOT NULL DEFAULT 'trialing',
  payment_status public.payment_status NOT NULL DEFAULT 'none',
  trial_start_at timestamptz NOT NULL,
  trial_end_at timestamptz NOT NULL,
  subscription_start_at timestamptz,
  current_period_start timestamptz,
  current_period_end timestamptz,
  renewal_date timestamptz,
  expiry_date timestamptz NOT NULL,
  cancelled_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  updated_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  CHECK (trial_end_at > trial_start_at)
);

CREATE INDEX idx_subscriptions_status_expiry ON public.subscriptions(status, expiry_date);

CREATE TRIGGER trg_subscriptions_updated_at
  BEFORE UPDATE ON public.subscriptions
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 8. Subscription Payments (Gateway-agnostic abstraction; never auto-marked verified)
CREATE TABLE public.subscription_payments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  subscription_id uuid NOT NULL REFERENCES public.subscriptions(id) ON DELETE CASCADE,
  provider text NOT NULL DEFAULT 'unassigned',
  provider_reference text,
  amount numeric(12, 2) NOT NULL CHECK (amount >= 0),
  currency_code text NOT NULL DEFAULT 'USD',
  status public.payment_status NOT NULL DEFAULT 'pending',
  verified_at timestamptz,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  updated_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

CREATE INDEX idx_subscription_payments_business_id ON public.subscription_payments(business_id);
CREATE INDEX idx_subscription_payments_subscription_id ON public.subscription_payments(subscription_id);

CREATE TRIGGER trg_subscription_payments_updated_at
  BEFORE UPDATE ON public.subscription_payments
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 9. Feature Entitlements (Premium features separately gated)
CREATE TABLE public.feature_entitlements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  subscription_id uuid NOT NULL REFERENCES public.subscriptions(id) ON DELETE CASCADE,
  feature_key public.entitlement_key NOT NULL,
  is_enabled boolean NOT NULL DEFAULT false,
  source text NOT NULL DEFAULT 'standard_plan',
  expires_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  updated_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  UNIQUE (business_id, feature_key)
);

CREATE INDEX idx_feature_entitlements_business_id ON public.feature_entitlements(business_id);

CREATE TRIGGER trg_feature_entitlements_updated_at
  BEFORE UPDATE ON public.feature_entitlements
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 10. Subscription Events (Includes deduplicated 30d/7d/1d trial reminder tracking)
CREATE TABLE public.subscription_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
  subscription_id uuid NOT NULL REFERENCES public.subscriptions(id) ON DELETE CASCADE,
  event_type text NOT NULL,
  dedupe_key text,
  is_read boolean NOT NULL DEFAULT false,
  payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

CREATE UNIQUE INDEX uq_subscription_events_dedupe
  ON public.subscription_events(subscription_id, dedupe_key)
  WHERE dedupe_key IS NOT NULL;
CREATE INDEX idx_subscription_events_business_id ON public.subscription_events(business_id, created_at DESC);
