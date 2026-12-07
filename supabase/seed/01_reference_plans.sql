-- Reference seed for local `supabase db reset` (no fake production records)
INSERT INTO public.subscription_plans (code, name, description, price_amount, currency_code, billing_interval, trial_months, is_active)
VALUES (
  'standard_monthly',
  'EzLook Standard',
  'Complete shop management system for one business location and one branch.',
  10.00,
  'USD',
  'month',
  6,
  true
)
ON CONFLICT (code) DO NOTHING;
