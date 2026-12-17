-- ============================================================================
-- Migration 01: Extensions, Private Schema, Enums, Domains & Shared Helpers
-- App: «Бананада» (от «Восьмой чаши»)
-- ============================================================================

-- 1. Dedicated schemas
-- Keep extensions out of `public` (Supabase Security Advisor: extension_in_public).
CREATE SCHEMA IF NOT EXISTS extensions;

-- Hosted-Supabase-safe grant (extensions schema may be owned by supabase_admin)
DO $$
BEGIN
  GRANT USAGE ON SCHEMA extensions TO postgres, anon, authenticated, service_role;
EXCEPTION
  WHEN insufficient_privilege THEN NULL;
END;
$$;

-- Unexposed internal schema for RLS helpers & trigger functions (never exposed by PostgREST).
CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC;
GRANT USAGE ON SCHEMA private TO postgres, service_role;

-- 2. Required PostgreSQL extensions
CREATE EXTENSION IF NOT EXISTS postgis WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS pg_trgm WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;

-- Ensure subsequent DDL in this session resolves PostGIS / pg_trgm types cleanly
SET search_path = public, extensions;

-- 3. Core Enum Types

-- Map point categories
CREATE TYPE public.point_type AS ENUM (
  'spot',
  'spring',
  'cache',
  'teahouse'
);

-- Visibility tiers (v1 uses public & private; club_only gated by entitlement; friends_only reserved)
CREATE TYPE public.point_visibility AS ENUM (
  'public',
  'private',
  'club_only',
  'friends_only'
);

-- Editorial badge — strictly personal mark of «Восьмая чаша», never sold
CREATE TYPE public.editorial_status AS ENUM (
  'none',
  'verified_by_8cha'
);

-- Separate honest commercial / barter partner badge
CREATE TYPE public.partner_tier AS ENUM (
  'none',
  'club_friend',
  'paid_partner'
);

-- Descriptive heat / brewing compatibility tags (non-permissive wording per RF law)
CREATE TYPE public.heat_level AS ENUM (
  'thermos_only',
  'burner_friendly',
  'stove_friendly'
);

-- Ambient silence / privacy level for tea spots
CREATE TYPE public.silence_level AS ENUM (
  'secluded',
  'calm',
  'busy'
);

-- Ordered trust hierarchy (PostgreSQL enum comparison follows declaration order)
CREATE TYPE public.trust_level AS ENUM (
  'newcomer',
  'trusted',
  'keeper',
  'admin'
);

-- Sanitary inspection status of a spring
CREATE TYPE public.ses_status AS ENUM (
  'unknown',
  'official_potable',
  'prohibited_sign'
);

-- All 9 tea categories from TZ + other
CREATE TYPE public.tea_category AS ENUM (
  'shu_puer',      -- Шу пуэр
  'sheng_puer',    -- Шэн пуэр
  'red_tea',       -- Красный
  'light_oolong',  -- Светлый улун
  'wuyi_oolong',   -- Уишаньский улун
  'dancong',       -- Даньцун
  'green_tea',     -- Зелёный
  'white_tea',     -- Белый
  'gaba_heicha',   -- Габа/Хэйча
  'other'          -- Другой
);

-- Community brewing rating for a tea on a specific spring water
CREATE TYPE public.tea_rating AS ENUM (
  'excellent',     -- Отлично раскрылся
  'good',          -- Нормально
  'poor'           -- Не подошла
);

-- Tea cache lifecycle modes
CREATE TYPE public.cache_mode AS ENUM (
  'one_time_gift', -- Разовый подарок
  'exchange'       -- Обменный сундучок
);

-- Offline-safe tea cache search formats
CREATE TYPE public.cache_format AS ENUM (
  'exact_point',   -- Точная точка + ориентир
  'radius_photo',  -- Радиус 50–200 м + фото-ориентир
  'radius_riddle', -- Радиус 50–200 м + загадка / фрагмент фото
  'tea_shelf'      -- Чайная полка у своих
);

-- Tea cache moderation & lifecycle states
CREATE TYPE public.cache_status AS ENUM (
  'pending_moderation',
  'active',
  'stale',
  'needs_check',
  'emergency_hidden',
  'archived',
  'rejected'
);

-- Supporting enums for spots, cache finds, moderation, media, auth & monetization
CREATE TYPE public.spot_location_kind AS ENUM (
  'forest',
  'shore',
  'viewpoint',
  'park',
  'quiet_corner',
  'other'
);

CREATE TYPE public.seasonality_kind AS ENUM (
  'all_year',
  'warm_season',
  'dry_weather',
  'winter_only'
);

CREATE TYPE public.cache_find_action AS ENUM (
  'found_and_kept',
  'found_and_replenished',
  'found_empty',
  'not_found'
);

CREATE TYPE public.report_target_type AS ENUM (
  'point',
  'comment',
  'photo',
  'measurement',
  'tea_review',
  'checkin',
  'cache_find'
);

CREATE TYPE public.report_status AS ENUM (
  'open',
  'reviewed_valid',
  'reviewed_dismissed',
  'auto_actioned'
);

CREATE TYPE public.media_upload_status AS ENUM (
  'pending',
  'attached',
  'deleted'
);

CREATE TYPE public.auth_challenge_status AS ENUM (
  'pending',
  'verified',
  'consumed',
  'expired'
);

CREATE TYPE public.entitlement_tier AS ENUM (
  'free',
  'club',
  'founder'
);

CREATE TYPE public.subscription_status AS ENUM (
  'active',
  'past_due',
  'canceled',
  'expired',
  'trialing'
);

-- 4. Reusable Domains
-- Nullable columns of these domains still allow NULL while enforcing bounds on non-NULL values.
CREATE DOMAIN public.ppm_value AS INTEGER
  CONSTRAINT ppm_value_range CHECK (VALUE >= 0 AND VALUE <= 2000);

CREATE DOMAIN public.ph_value AS NUMERIC(3,1)
  CONSTRAINT ph_value_range CHECK (VALUE >= 4.0 AND VALUE <= 10.0);

CREATE DOMAIN public.semver_text AS TEXT
  CONSTRAINT semver_text_format CHECK (VALUE ~ '^[0-9]+\.[0-9]+\.[0-9]+$');

-- 5. Shared Trigger & Pure Utility Helpers
CREATE OR REPLACE FUNCTION private.set_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
BEGIN
  NEW.updated_at := pg_catalog.now();
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.set_updated_at() FROM PUBLIC, anon, authenticated;

-- Anti-Spam Link & Obfuscation Detector for Newcomers (used across Migrations 3, 4, 5, 7)
CREATE OR REPLACE FUNCTION private.contains_link_or_obfuscation(p_text TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
IMMUTABLE
SECURITY INVOKER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_norm TEXT;
BEGIN
  IF p_text IS NULL OR btrim(p_text) = '' THEN
    RETURN FALSE;
  END IF;

  -- Strip zero-width & soft-hyphen obfuscation characters and lowercase
  v_norm := lower(regexp_replace(p_text, E'[\\u200B-\\u200D\\uFEFF\\u00AD]', '', 'g'));

  -- 1. Explicit URL schemes (including hxxp/hxxps obfuscation) or www.
  IF v_norm ~ '(https?|hxxps?|ftp|tg)\s*://'
     OR v_norm ~ '\mwww\s*\.' THEN
    RETURN TRUE;
  END IF;

  -- 2. Telegram / social handles (@username, >= 4 chars)
  IF v_norm ~ '(^|[^a-z0-9_])@[a-z][a-z0-9_]{3,}' THEN
    RETURN TRUE;
  END IF;

  -- 3. Messengers & URL shorteners (including spaced/bracketed/Russian-word dot obfuscation)
  IF v_norm ~ '\m(t|telegram|wa|vk|ok|bit|clck|goo|youtu|tinyurl|cutt|rb|is)\s*(\.|\[dot\]|\(dot\)|\{dot\}|\[\.\]|\(\.\)|\{\.\}|\s+точк[ауеи]\s+)\s*(me|com|ru|ly|gl|be|gd|gy|cc)\M' THEN
    RETURN TRUE;
  END IF;

  -- 4. Standard Latin domain names with common TLDs (safe against "pH 7.2", "18.30", Russian prose)
  IF v_norm ~ '(^|[^a-z0-9])[a-z0-9][a-z0-9-]{1,61}\.(ru|su|com|net|org|io|me|ws|info|biz|xyz|top|site|online|shop|store|cc|gg|ly|to|link|click|club|pro|tv|app|dev|kz|by|ua)($|[^a-z0-9])' THEN
    RETURN TRUE;
  END IF;

  -- 5. Cyrillic .рф domains
  IF v_norm ~ '[а-яё0-9-]{2,}\.рф($|[^а-яё0-9])' THEN
    RETURN TRUE;
  END IF;

  -- 6. Explicit obfuscated dot tokens followed by a TLD
  IF v_norm ~ '(\[dot\]|\(dot\)|\{dot\}|\[\.\]|\(\.\)|\{\.\}|\sточк[ауеи]\s)\s*(ru|su|com|net|org|io|me|ws|рф|rf|xyz|top|shop|store|ly|cc|gg)($|[^a-zа-яё0-9])' THEN
    RETURN TRUE;
  END IF;

  RETURN FALSE;
END;
$$;

REVOKE ALL ON FUNCTION private.contains_link_or_obfuscation(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.contains_link_or_obfuscation(TEXT) TO authenticated, service_role;
