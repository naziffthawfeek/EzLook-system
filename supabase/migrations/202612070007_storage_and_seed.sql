-- EzLook Migration 0007: Private Storage Buckets & Reference Subscription Plan Seed

-- 1. Create private bucket for business attachments (expense receipts, import files)
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'business-attachments',
  'business-attachments',
  false,
  5242880,
  ARRAY['image/jpeg', 'image/png', 'image/webp', 'application/pdf', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', 'text/csv']
)
ON CONFLICT (id) DO NOTHING;

-- Storage RLS: path must start with {business_id}/...
CREATE POLICY "business_attachments_select"
  ON storage.objects FOR SELECT
  TO authenticated
  USING (
    bucket_id = 'business-attachments'
    AND (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    AND public.is_business_member(((storage.foldername(name))[1])::uuid)
  );

CREATE POLICY "business_attachments_insert"
  ON storage.objects FOR INSERT
  TO authenticated
  WITH CHECK (
    bucket_id = 'business-attachments'
    AND (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    AND public.is_business_member(((storage.foldername(name))[1])::uuid)
    AND public.is_business_writable(((storage.foldername(name))[1])::uuid)
  );

CREATE POLICY "business_attachments_delete"
  ON storage.objects FOR DELETE
  TO authenticated
  USING (
    bucket_id = 'business-attachments'
    AND (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    AND public.is_business_member(((storage.foldername(name))[1])::uuid)
    AND public.is_business_writable(((storage.foldername(name))[1])::uuid)
  );

-- 2. Reference Standard Subscription Plan (USD 10/month, 6-month trial)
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
ON CONFLICT (code) DO UPDATE SET
  name = EXCLUDED.name,
  description = EXCLUDED.description,
  price_amount = EXCLUDED.price_amount,
  currency_code = EXCLUDED.currency_code,
  billing_interval = EXCLUDED.billing_interval,
  trial_months = EXCLUDED.trial_months,
  is_active = EXCLUDED.is_active;
