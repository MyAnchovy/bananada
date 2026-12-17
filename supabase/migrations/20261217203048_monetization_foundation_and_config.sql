-- ============================================================================
-- Migration 06: App Config, Feature Flags, Subscriptions, Entitlements & Partners
-- App: «Бананада» (от «Восьмой чаши»)
-- Note: Monetization tables are provisioned from Day 1, disabled in beta via app_config.
-- ============================================================================

SET search_path = public, extensions;

-- 1. Singleton App Config & Remote Feature Flags
CREATE TABLE public.app_config (
  id SMALLINT PRIMARY KEY DEFAULT 1
    CONSTRAINT app_config_singleton CHECK (id = 1),
  min_app_version public.semver_text NOT NULL DEFAULT '1.0.0',
  latest_app_version public.semver_text NOT NULL DEFAULT '1.0.0',
  update_url TEXT
    CONSTRAINT app_config_update_url_https CHECK (
      update_url IS NULL OR (char_length(update_url) <= 500 AND update_url ~* '^https://')
    ),
  map_style_url TEXT
    CONSTRAINT app_config_map_style_url_https CHECK (
      map_style_url IS NULL OR (char_length(map_style_url) <= 500 AND map_style_url ~* '^https://')
    ),
  feature_flags JSONB NOT NULL DEFAULT '{
    "monetization_enabled": false,
    "club_subscription_enabled": false,
    "partners_enabled": false,
    "partner_qr_enabled": false,
    "donations_enabled": false,
    "invite_only_beta": false,
    "cache_creation_enabled": true,
    "telegram_auth_enabled": true,
    "water_guide_enabled": false,
    "offline_free_limit": 5
  }'::jsonb
    CONSTRAINT app_config_feature_flags_object CHECK (jsonb_typeof(feature_flags) = 'object'),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TRIGGER trg_app_config_updated_at
  BEFORE UPDATE ON public.app_config
  FOR EACH ROW
  EXECUTE FUNCTION private.set_updated_at();

-- Seed singleton beta configuration (all monetization flags OFF by default)
INSERT INTO public.app_config (
  id,
  min_app_version,
  latest_app_version,
  feature_flags
)
VALUES (
  1,
  '1.0.0',
  '1.0.0',
  '{
    "monetization_enabled": false,
    "club_subscription_enabled": false,
    "partners_enabled": false,
    "partner_qr_enabled": false,
    "donations_enabled": false,
    "invite_only_beta": false,
    "cache_creation_enabled": true,
    "telegram_auth_enabled": true,
    "water_guide_enabled": false,
    "offline_free_limit": 5
  }'::jsonb
)
ON CONFLICT (id) DO NOTHING;

REVOKE ALL ON TABLE public.app_config FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.app_config TO anon, authenticated;
GRANT UPDATE (
  min_app_version,
  latest_app_version,
  update_url,
  map_style_url,
  feature_flags
) ON TABLE public.app_config TO authenticated; -- restricted strictly to admin by RLS
GRANT ALL ON TABLE public.app_config TO service_role;

-- 2. Subscriptions (Store-Agnostic Billing Ledger: YooKassa, Robokassa, RuStore, Manual)
CREATE TABLE public.subscriptions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.public_profiles(id) ON DELETE CASCADE,
  provider TEXT NOT NULL
    CONSTRAINT subscriptions_provider_allowed CHECK (
      provider IN ('yookassa', 'robokassa', 'cloudpayments', 'rustore', 'telegram_stars', 'manual_grant')
    ),
  external_subscription_id TEXT UNIQUE
    CONSTRAINT subscriptions_ext_id_len CHECK (
      external_subscription_id IS NULL OR char_length(external_subscription_id) <= 200
    ),
  plan_code TEXT NOT NULL
    CONSTRAINT subscriptions_plan_code_len CHECK (char_length(btrim(plan_code)) BETWEEN 1 AND 64),
  tier public.entitlement_tier NOT NULL DEFAULT 'club'
    CONSTRAINT subscriptions_tier_paid CHECK (tier <> 'free'),
  status public.subscription_status NOT NULL DEFAULT 'active',
  amount_rub NUMERIC(10,2)
    CONSTRAINT subscriptions_amount_nonneg CHECK (amount_rub IS NULL OR amount_rub >= 0),
  current_period_start TIMESTAMPTZ NOT NULL DEFAULT now(),
  current_period_end TIMESTAMPTZ NOT NULL,
  canceled_at TIMESTAMPTZ,
  metadata JSONB NOT NULL DEFAULT '{}'::jsonb
    CONSTRAINT subscriptions_metadata_object CHECK (jsonb_typeof(metadata) = 'object'),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),

  CONSTRAINT subscriptions_period_valid CHECK (current_period_end > current_period_start)
);

-- Non-partial FK index
CREATE INDEX subscriptions_user_status_idx
  ON public.subscriptions (user_id, status, current_period_end DESC);

CREATE INDEX subscriptions_expiring_idx
  ON public.subscriptions (current_period_end)
  WHERE status IN ('active', 'trialing', 'past_due');

CREATE TRIGGER trg_subscriptions_updated_at
  BEFORE UPDATE ON public.subscriptions
  FOR EACH ROW
  EXECUTE FUNCTION private.set_updated_at();

-- Written strictly by payment webhooks / admin via service_role
REVOKE ALL ON TABLE public.subscriptions FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.subscriptions TO authenticated;
GRANT ALL ON TABLE public.subscriptions TO service_role;

-- 3. User Entitlements (Single Server Source of Truth: free | club | founder)
CREATE TABLE public.user_entitlements (
  user_id UUID PRIMARY KEY REFERENCES public.public_profiles(id) ON DELETE CASCADE,
  tier public.entitlement_tier NOT NULL DEFAULT 'free',
  expires_at TIMESTAMPTZ,
  offline_cards_limit INT NOT NULL DEFAULT 5
    CONSTRAINT user_entitlements_offline_limit_nonneg CHECK (offline_cards_limit >= 0),
  can_download_regions BOOLEAN NOT NULL DEFAULT FALSE,
  can_access_club_spots BOOLEAN NOT NULL DEFAULT FALSE,
  can_use_qr_discount BOOLEAN NOT NULL DEFAULT FALSE,
  source_subscription_id UUID REFERENCES public.subscriptions(id) ON DELETE SET NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX user_entitlements_source_sub_idx
  ON public.user_entitlements (source_subscription_id)
  WHERE source_subscription_id IS NOT NULL;

CREATE INDEX user_entitlements_tier_expires_idx
  ON public.user_entitlements (tier, expires_at)
  WHERE tier <> 'free';

CREATE TRIGGER trg_user_entitlements_updated_at
  BEFORE UPDATE ON public.user_entitlements
  FOR EACH ROW
  EXECUTE FUNCTION private.set_updated_at();

-- Written strictly by server / webhooks via service_role (users cannot self-upgrade)
REVOKE ALL ON TABLE public.user_entitlements FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.user_entitlements TO authenticated;
GRANT ALL ON TABLE public.user_entitlements TO service_role;

-- Auto-create default 'free' entitlement whenever a public_profile is created
CREATE OR REPLACE FUNCTION private.handle_new_profile_entitlement()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
BEGIN
  INSERT INTO public.user_entitlements (user_id, tier)
  VALUES (NEW.id, 'free')
  ON CONFLICT (user_id) DO NOTHING;
  RETURN NULL;
END;
$$;

REVOKE ALL ON FUNCTION private.handle_new_profile_entitlement() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_public_profiles_init_entitlement
  AFTER INSERT ON public.public_profiles
  FOR EACH ROW
  EXECUTE FUNCTION private.handle_new_profile_entitlement();

-- Backfill any existing profiles (idempotent)
INSERT INTO public.user_entitlements (user_id, tier)
SELECT id, 'free'::public.entitlement_tier
FROM public.public_profiles
ON CONFLICT (user_id) DO NOTHING;

-- 4. Partners (Club Friends & Paid Teahouse Partners, FZ-38 erid-ready)
CREATE TABLE public.partners (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  point_id UUID NOT NULL UNIQUE REFERENCES public.points(id) ON DELETE CASCADE,
  partner_tier public.partner_tier NOT NULL DEFAULT 'club_friend'
    CONSTRAINT partners_tier_not_none CHECK (partner_tier <> 'none'),
  club_discount_text TEXT
    CONSTRAINT partners_discount_text_len CHECK (club_discount_text IS NULL OR char_length(club_discount_text) <= 300),
  erid_token TEXT
    CONSTRAINT partners_erid_token_len CHECK (erid_token IS NULL OR char_length(btrim(erid_token)) BETWEEN 4 AND 128),
  advertiser_info TEXT
    CONSTRAINT partners_advertiser_info_len CHECK (advertiser_info IS NULL OR char_length(advertiser_info) <= 500),
  booking_url TEXT
    CONSTRAINT partners_booking_url_https CHECK (
      booking_url IS NULL OR (char_length(booking_url) <= 500 AND booking_url ~* '^https://')
    ),
  telegram_url TEXT
    CONSTRAINT partners_telegram_url_https CHECK (
      telegram_url IS NULL OR (char_length(telegram_url) <= 300 AND telegram_url ~* '^https://t\.me/')
    ),
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX partners_active_tier_idx
  ON public.partners (partner_tier)
  WHERE is_active = TRUE;

CREATE TRIGGER trg_partners_updated_at
  BEFORE UPDATE ON public.partners
  FOR EACH ROW
  EXECUTE FUNCTION private.set_updated_at();

-- Validate partners.point_id is a teahouse & sync points.is_partner / partner_tier
CREATE OR REPLACE FUNCTION private.validate_partner_point()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.points
    WHERE id = NEW.point_id AND point_type = 'teahouse'::public.point_type
  ) THEN
    RAISE EXCEPTION 'partners.point_id must reference a point of type teahouse' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.validate_partner_point() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_partners_validate_point
  BEFORE INSERT OR UPDATE OF point_id ON public.partners
  FOR EACH ROW
  EXECUTE FUNCTION private.validate_partner_point();

CREATE OR REPLACE FUNCTION private.sync_point_partner_status()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    UPDATE public.points
    SET is_partner = FALSE,
        partner_tier = 'none',
        updated_at = now()
    WHERE id = OLD.point_id;
  ELSE
    -- Reset old point when partner record is reassigned to a different teahouse point
    IF TG_OP = 'UPDATE' AND OLD.point_id IS DISTINCT FROM NEW.point_id THEN
      UPDATE public.points
      SET is_partner = FALSE,
          partner_tier = 'none',
          updated_at = now()
      WHERE id = OLD.point_id;
    END IF;

    UPDATE public.points
    SET is_partner = NEW.is_active,
        partner_tier = CASE
          WHEN NEW.is_active THEN NEW.partner_tier
          ELSE 'none'::public.partner_tier
        END,
        updated_at = now()
    WHERE id = NEW.point_id;
  END IF;
  RETURN NULL;
END;
$$;

REVOKE ALL ON FUNCTION private.sync_point_partner_status() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_partners_sync_point
  AFTER INSERT OR UPDATE OF is_active, partner_tier, point_id OR DELETE
  ON public.partners
  FOR EACH ROW
  EXECUTE FUNCTION private.sync_point_partner_status();

REVOKE ALL ON TABLE public.partners FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.partners TO anon, authenticated;
GRANT INSERT, UPDATE ON TABLE public.partners TO authenticated; -- restricted strictly to admin by RLS
GRANT ALL ON TABLE public.partners TO service_role;

-- 5. Partner QR Discount Redemptions (60s Dynamic QR Anti-Replay Ledger)
CREATE TABLE public.partner_redemptions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  partner_id UUID NOT NULL REFERENCES public.partners(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.public_profiles(id) ON DELETE CASCADE,
  qr_nonce TEXT NOT NULL UNIQUE
    CONSTRAINT partner_redemptions_nonce_len CHECK (char_length(qr_nonce) BETWEEN 8 AND 128),
  discount_applied_text TEXT
    CONSTRAINT partner_redemptions_discount_len CHECK (
      discount_applied_text IS NULL OR char_length(discount_applied_text) <= 200
    ),
  redeemed_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Non-partial FK indexes
CREATE INDEX partner_redemptions_partner_time_idx
  ON public.partner_redemptions (partner_id, redeemed_at DESC);

CREATE INDEX partner_redemptions_user_time_idx
  ON public.partner_redemptions (user_id, redeemed_at DESC);

-- Written strictly by server QR verification Edge Function via service_role
REVOKE ALL ON TABLE public.partner_redemptions FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.partner_redemptions TO authenticated;
GRANT ALL ON TABLE public.partner_redemptions TO service_role;
