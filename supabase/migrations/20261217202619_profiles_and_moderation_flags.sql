-- ============================================================================
-- Migration 02: Public Profiles, Private Accounts, Moderation Flags &
--               Core Identity/Trust Security Helpers
-- App: «Бананада» (от «Восьмой чаши»)
-- ============================================================================

SET search_path = public, extensions;

-- Allow RLS policies and SECURITY INVOKER triggers to traverse the unexposed `private` schema.
-- Only explicitly granted functions inside `private` are executable; PostgREST never exposes `private`.
GRANT USAGE ON SCHEMA private TO anon, authenticated;

-- 1. Public Profiles (safe, non-PII public identity)
CREATE TABLE public.public_profiles (
  id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  display_name TEXT NOT NULL DEFAULT 'Чайный путник'
    CONSTRAINT public_profiles_display_name_len CHECK (char_length(btrim(display_name)) BETWEEN 2 AND 50),
  avatar_url TEXT
    CONSTRAINT public_profiles_avatar_url_len CHECK (avatar_url IS NULL OR char_length(avatar_url) <= 500),
  city TEXT
    CONSTRAINT public_profiles_city_len CHECK (city IS NULL OR char_length(btrim(city)) BETWEEN 2 AND 80),
  trust_level public.trust_level NOT NULL DEFAULT 'newcomer',
  verified_contributions INT NOT NULL DEFAULT 0
    CONSTRAINT public_profiles_verified_contributions_nonneg CHECK (verified_contributions >= 0),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX public_profiles_trust_level_idx
  ON public.public_profiles (trust_level)
  WHERE trust_level <> 'newcomer';

CREATE INDEX public_profiles_city_idx
  ON public.public_profiles (city)
  WHERE city IS NOT NULL;

CREATE TRIGGER trg_public_profiles_updated_at
  BEFORE UPDATE ON public.public_profiles
  FOR EACH ROW
  EXECUTE FUNCTION private.set_updated_at();

-- Defense-in-depth (SECURITY INVOKER): blocks client self-escalation of trust_level / verified_contributions
CREATE OR REPLACE FUNCTION private.guard_public_profiles_update()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, extensions
AS $$
BEGIN
  IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin') THEN
    IF NEW.id IS DISTINCT FROM OLD.id THEN
      RAISE EXCEPTION 'Cannot change profile id' USING ERRCODE = '42501';
    END IF;
    IF NEW.trust_level IS DISTINCT FROM OLD.trust_level THEN
      RAISE EXCEPTION 'Cannot modify trust_level directly' USING ERRCODE = '42501';
    END IF;
    IF NEW.verified_contributions IS DISTINCT FROM OLD.verified_contributions THEN
      RAISE EXCEPTION 'Cannot modify verified_contributions directly' USING ERRCODE = '42501';
    END IF;
    IF NEW.created_at IS DISTINCT FROM OLD.created_at THEN
      RAISE EXCEPTION 'Cannot modify created_at' USING ERRCODE = '42501';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_public_profiles_update() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_public_profiles_guard_update
  BEFORE UPDATE ON public.public_profiles
  FOR EACH ROW
  EXECUTE FUNCTION private.guard_public_profiles_update();

-- Strict column-level grants on public_profiles
REVOKE ALL ON TABLE public.public_profiles FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.public_profiles TO anon, authenticated;
GRANT UPDATE (display_name, avatar_url, city) ON TABLE public.public_profiles TO authenticated;
GRANT ALL ON TABLE public.public_profiles TO service_role;

-- 2. Private Accounts (PII, notification preferences, Telegram link — strictly owner-only)
CREATE TABLE public.private_accounts (
  id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  email_normalized TEXT UNIQUE
    CONSTRAINT private_accounts_email_len CHECK (email_normalized IS NULL OR char_length(email_normalized) <= 320),
  telegram_user_id BIGINT UNIQUE
    CONSTRAINT private_accounts_tg_id_pos CHECK (telegram_user_id IS NULL OR telegram_user_id > 0),
  notify_new_cache BOOLEAN NOT NULL DEFAULT TRUE,
  notify_cache_found BOOLEAN NOT NULL DEFAULT TRUE,
  notify_spring_update BOOLEAN NOT NULL DEFAULT TRUE,
  notify_replies BOOLEAN NOT NULL DEFAULT TRUE,
  accepted_terms_at TIMESTAMPTZ,
  accepted_privacy_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TRIGGER trg_private_accounts_updated_at
  BEFORE UPDATE ON public.private_accounts
  FOR EACH ROW
  EXECUTE FUNCTION private.set_updated_at();

-- Defense-in-depth (SECURITY INVOKER): client cannot forge telegram_user_id or email_normalized
CREATE OR REPLACE FUNCTION private.guard_private_accounts_update()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, extensions
AS $$
BEGIN
  IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin') THEN
    IF NEW.id IS DISTINCT FROM OLD.id THEN
      RAISE EXCEPTION 'Cannot change account id' USING ERRCODE = '42501';
    END IF;
    IF NEW.email_normalized IS DISTINCT FROM OLD.email_normalized THEN
      RAISE EXCEPTION 'Cannot modify email_normalized directly' USING ERRCODE = '42501';
    END IF;
    IF NEW.telegram_user_id IS DISTINCT FROM OLD.telegram_user_id THEN
      RAISE EXCEPTION 'Cannot modify telegram_user_id directly; use Telegram auth flow' USING ERRCODE = '42501';
    END IF;
    IF NEW.created_at IS DISTINCT FROM OLD.created_at THEN
      RAISE EXCEPTION 'Cannot modify created_at' USING ERRCODE = '42501';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_private_accounts_update() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_private_accounts_guard_update
  BEFORE UPDATE ON public.private_accounts
  FOR EACH ROW
  EXECUTE FUNCTION private.guard_private_accounts_update();

-- Strict column-level grants on private_accounts (never exposed to anon)
REVOKE ALL ON TABLE public.private_accounts FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.private_accounts TO authenticated;
GRANT UPDATE (
  notify_new_cache,
  notify_cache_found,
  notify_spring_update,
  notify_replies,
  accepted_terms_at,
  accepted_privacy_at
) ON TABLE public.private_accounts TO authenticated;
GRANT ALL ON TABLE public.private_accounts TO service_role;

-- 3. User Moderation Flags (COMPLETELY HIDDEN from anon & authenticated)
CREATE TABLE public.user_moderation_flags (
  user_id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  is_shadowbanned BOOLEAN NOT NULL DEFAULT FALSE,
  is_banned BOOLEAN NOT NULL DEFAULT FALSE,
  ban_reason TEXT
    CONSTRAINT user_moderation_flags_ban_reason_len CHECK (ban_reason IS NULL OR char_length(ban_reason) <= 500),
  updated_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX user_moderation_flags_updated_by_idx
  ON public.user_moderation_flags (updated_by)
  WHERE updated_by IS NOT NULL;

CREATE INDEX user_moderation_flags_shadowbanned_idx
  ON public.user_moderation_flags (user_id)
  WHERE is_shadowbanned = TRUE;

CREATE INDEX user_moderation_flags_banned_idx
  ON public.user_moderation_flags (user_id)
  WHERE is_banned = TRUE;

CREATE TRIGGER trg_user_moderation_flags_updated_at
  BEFORE UPDATE ON public.user_moderation_flags
  FOR EACH ROW
  EXECUTE FUNCTION private.set_updated_at();

-- Hard privilege revocation: normal users can NEVER read or write moderation flags
REVOKE ALL ON TABLE public.user_moderation_flags FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE public.user_moderation_flags TO service_role;

-- 4. Narrow SECURITY DEFINER Identity & Trust Helpers (strictly scoped to caller auth.uid())
CREATE OR REPLACE FUNCTION private.current_user_trust_level()
RETURNS public.trust_level
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
  SELECT pp.trust_level
  FROM public.public_profiles pp
  WHERE pp.id = (SELECT auth.uid());
$$;

REVOKE ALL ON FUNCTION private.current_user_trust_level() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.current_user_trust_level() TO authenticated, service_role;

CREATE OR REPLACE FUNCTION private.is_current_user_banned()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.user_moderation_flags umf
    WHERE umf.user_id = (SELECT auth.uid())
      AND umf.is_banned = TRUE
  );
$$;

REVOKE ALL ON FUNCTION private.is_current_user_banned() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_current_user_banned() TO authenticated, service_role;

CREATE OR REPLACE FUNCTION private.is_current_user_admin()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.public_profiles pp
    LEFT JOIN public.user_moderation_flags umf ON umf.user_id = pp.id
    WHERE pp.id = (SELECT auth.uid())
      AND pp.trust_level = 'admin'::public.trust_level
      AND COALESCE(umf.is_banned, FALSE) = FALSE
  );
$$;

REVOKE ALL ON FUNCTION private.is_current_user_admin() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_current_user_admin() TO authenticated, service_role;

CREATE OR REPLACE FUNCTION private.is_current_user_moderator()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.public_profiles pp
    LEFT JOIN public.user_moderation_flags umf ON umf.user_id = pp.id
    WHERE pp.id = (SELECT auth.uid())
      AND pp.trust_level IN ('keeper'::public.trust_level, 'admin'::public.trust_level)
      AND COALESCE(umf.is_banned, FALSE) = FALSE
  );
$$;

REVOKE ALL ON FUNCTION private.is_current_user_moderator() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_current_user_moderator() TO authenticated, service_role;

CREATE OR REPLACE FUNCTION private.is_current_user_trusted_or_above()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.public_profiles pp
    LEFT JOIN public.user_moderation_flags umf ON umf.user_id = pp.id
    WHERE pp.id = (SELECT auth.uid())
      AND pp.trust_level >= 'trusted'::public.trust_level
      AND COALESCE(umf.is_banned, FALSE) = FALSE
  );
$$;

REVOKE ALL ON FUNCTION private.is_current_user_trusted_or_above() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_current_user_trusted_or_above() TO authenticated, service_role;

-- Invisible shadowban visibility check for RLS policies
CREATE OR REPLACE FUNCTION private.is_author_publicly_visible(p_author_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
  SELECT
    p_author_id IS NULL
    OR p_author_id = (SELECT auth.uid())
    OR (
      (SELECT auth.uid()) IS NOT NULL
      AND private.is_current_user_moderator()
    )
    OR NOT EXISTS (
      SELECT 1
      FROM public.user_moderation_flags umf
      WHERE umf.user_id = p_author_id
        AND (umf.is_shadowbanned = TRUE OR umf.is_banned = TRUE)
    );
$$;

REVOKE ALL ON FUNCTION private.is_author_publicly_visible(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.is_author_publicly_visible(UUID) TO anon, authenticated, service_role;

-- 5. Email Normalization Helper (blocks +alias & Gmail dot Sybil accounts)
CREATE OR REPLACE FUNCTION private.normalize_email(p_email TEXT)
RETURNS TEXT
LANGUAGE plpgsql
IMMUTABLE
SECURITY INVOKER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_clean TEXT;
  v_at_pos INT;
  v_local TEXT;
  v_domain TEXT;
BEGIN
  IF p_email IS NULL THEN
    RETURN NULL;
  END IF;

  v_clean := lower(btrim(p_email));
  IF v_clean = '' THEN
    RETURN NULL;
  END IF;

  v_at_pos := position('@' IN v_clean);
  IF v_at_pos <= 1 OR v_at_pos >= char_length(v_clean) THEN
    RETURN NULL;
  END IF;

  v_local := substr(v_clean, 1, v_at_pos - 1);
  v_domain := substr(v_clean, v_at_pos + 1);

  -- Strip subaddressing (+alias)
  v_local := split_part(v_local, '+', 1);

  -- Normalize Gmail / Googlemail dot-insensitivity
  IF v_domain IN ('gmail.com', 'googlemail.com') THEN
    v_domain := 'gmail.com';
    v_local := replace(v_local, '.', '');
  END IF;

  IF v_local = '' THEN
    RETURN NULL;
  END IF;

  RETURN v_local || '@' || v_domain;
END;
$$;

REVOKE ALL ON FUNCTION private.normalize_email(TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.normalize_email(TEXT) TO service_role;

-- 6. Auth Triggers: Auto-create Profile, Private Account & Moderation Flags on Signup
-- NEVER reads authorization/role claims from raw_user_meta_data!
CREATE OR REPLACE FUNCTION private.handle_new_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_raw_name TEXT;
  v_display_name TEXT;
  v_email_norm TEXT;
BEGIN
  -- Cosmetic display_name only (sanitized, truncated & trimmed BEFORE length check!)
  v_raw_name := NEW.raw_user_meta_data ->> 'display_name';
  IF v_raw_name IS NOT NULL THEN
    v_raw_name := regexp_replace(v_raw_name, '[[:cntrl:]]', '', 'g');
    v_raw_name := btrim(left(btrim(v_raw_name), 50));
  END IF;

  IF v_raw_name IS NULL OR char_length(v_raw_name) < 2 THEN
    v_display_name := 'Чайный путник';
  ELSE
    v_display_name := v_raw_name;
  END IF;

  v_email_norm := private.normalize_email(NEW.email);

  INSERT INTO public.public_profiles (id, display_name)
  VALUES (NEW.id, v_display_name)
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.private_accounts (id, email_normalized)
  VALUES (NEW.id, v_email_norm)
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.user_moderation_flags (user_id)
  VALUES (NEW.id)
  ON CONFLICT (user_id) DO NOTHING;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.handle_new_user() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION private.handle_new_user();

-- Keep email_normalized synchronized if a user links or changes their email in auth.users
CREATE OR REPLACE FUNCTION private.handle_user_email_updated()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
BEGIN
  IF NEW.email IS DISTINCT FROM OLD.email THEN
    UPDATE public.private_accounts
    SET email_normalized = private.normalize_email(NEW.email),
        updated_at = now()
    WHERE id = NEW.id;
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.handle_user_email_updated() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER on_auth_user_email_updated
  AFTER UPDATE OF email ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION private.handle_user_email_updated();
