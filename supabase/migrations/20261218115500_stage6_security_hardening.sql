-- ============================================================================
-- Migration 12: Stage 6 Security Hardening (Closes all P0, P1, P2 findings)
-- App: «Бананада» (от «Восьмой чаши»)
-- ============================================================================

SET search_path = public, extensions;

-- ============================================================================
-- SECTION 1: P0-1 Block @telegram.bananada.app Account Pre-Hijacking & Squatting
-- ============================================================================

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
  v_auth_origin TEXT;
BEGIN
  v_email_norm := private.normalize_email(NEW.email);
  v_auth_origin := COALESCE(NEW.raw_app_meta_data ->> 'auth_origin', '');

  -- Strictly reserve @telegram.bananada.app exclusively for server-side telegram-auth
  IF (
       (v_email_norm IS NOT NULL AND v_email_norm LIKE '%@telegram.bananada.app')
       OR lower(btrim(COALESCE(NEW.email, ''))) LIKE '%@telegram.bananada.app'
     )
     AND v_auth_origin <> 'telegram_bot' THEN
    RAISE EXCEPTION 'Reserved email domain' USING ERRCODE = '42501';
  END IF;

  -- Cosmetic display_name only (sanitized, truncated & trimmed BEFORE length check)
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

CREATE OR REPLACE FUNCTION private.handle_user_email_updated()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_new_norm TEXT;
BEGIN
  IF NEW.email IS DISTINCT FROM OLD.email THEN
    v_new_norm := private.normalize_email(NEW.email);
    IF v_new_norm IS NOT NULL AND v_new_norm LIKE '%@telegram.bananada.app' THEN
      RAISE EXCEPTION 'Reserved email domain' USING ERRCODE = '42501';
    END IF;

    UPDATE public.private_accounts
    SET email_normalized = v_new_norm,
        updated_at = now()
    WHERE id = NEW.id;
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.handle_user_email_updated() FROM PUBLIC, anon, authenticated;

-- ============================================================================
-- SECTION 2: P0-4 Fix `delete-account` Cascade Crash on `public.reports` CHECK
-- ============================================================================

ALTER TABLE public.reports
  DROP CONSTRAINT IF EXISTS reports_reporter_required_unless_emergency;

CREATE OR REPLACE FUNCTION private.prepare_report_write()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, extensions
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    -- Enforce reporter requirement strictly on INSERT so ON DELETE SET NULL cascades cleanly
    IF NEW.reporter_id IS NULL AND NEW.is_emergency_suspicious = FALSE THEN
      RAISE EXCEPTION 'reporter_id is required unless is_emergency_suspicious is true'
        USING ERRCODE = '23514';
    END IF;

    NEW.status := 'open'::public.report_status;
    NEW.resolved_by := NULL;
    NEW.resolved_at := NULL;

    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin') THEN
      IF NEW.is_emergency_suspicious = TRUE THEN
        RAISE EXCEPTION 'Use report_suspicious_cache() RPC for emergency cache alerts'
          USING ERRCODE = '42501';
      END IF;
      NEW.reporter_fingerprint := NULL;

      PERFORM private.validate_and_lock_report_submission(NEW.target_type, NEW.target_id);
      NEW.weight := private.current_user_report_weight();
    ELSE
      NEW.weight := private.compute_weight_for_user(NEW.reporter_id);
    END IF;

  ELSIF TG_OP = 'UPDATE' THEN
    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin') THEN
      IF NEW.id IS DISTINCT FROM OLD.id
         OR NEW.target_type IS DISTINCT FROM OLD.target_type
         OR NEW.target_id IS DISTINCT FROM OLD.target_id
         OR NEW.reporter_id IS DISTINCT FROM OLD.reporter_id
         OR NEW.reporter_fingerprint IS DISTINCT FROM OLD.reporter_fingerprint
         OR NEW.reason IS DISTINCT FROM OLD.reason
         OR NEW.details IS DISTINCT FROM OLD.details
         OR NEW.is_emergency_suspicious IS DISTINCT FROM OLD.is_emergency_suspicious
         OR NEW.weight IS DISTINCT FROM OLD.weight
         OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
        RAISE EXCEPTION 'Cannot modify immutable report fields' USING ERRCODE = '42501';
      END IF;

      IF NEW.status <> 'open'::public.report_status AND OLD.status = 'open'::public.report_status THEN
        NEW.resolved_by := (SELECT auth.uid());
        NEW.resolved_at := now();
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.prepare_report_write() FROM PUBLIC, anon, authenticated;

-- ============================================================================
-- SECTION 3: P1-1 Per-IP Throttling & Hardened Telegram Auth Challenge RPCs
-- ============================================================================

ALTER TABLE public.auth_challenges
  ADD COLUMN IF NOT EXISTS requester_ip_hash TEXT
    CONSTRAINT auth_challenges_ip_hash_len CHECK (
      requester_ip_hash IS NULL OR char_length(requester_ip_hash) <= 64
    );

CREATE INDEX IF NOT EXISTS auth_challenges_ip_auth_recent_idx
  ON public.auth_challenges (requester_ip_hash, created_at DESC)
  WHERE challenge_code LIKE 'auth\_%';

CREATE INDEX IF NOT EXISTS auth_challenges_auth_recent_idx
  ON public.auth_challenges (created_at DESC)
  WHERE challenge_code LIKE 'auth\_%';

-- Cancel a pending auth challenge explicitly when user taps «Отмена» in @bananada_bot
CREATE OR REPLACE FUNCTION public.cancel_telegram_auth_challenge(
  p_code TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_rows INT := 0;
BEGIN
  IF p_code IS NULL OR p_code !~ '^auth_[a-f0-9]{32}$' THEN
    RETURN FALSE;
  END IF;

  UPDATE public.auth_challenges
  SET status = 'expired'::public.auth_challenge_status
  WHERE challenge_code = p_code
    AND status IN ('pending'::public.auth_challenge_status, 'verified'::public.auth_challenge_status);

  GET DIAGNOSTICS v_rows = ROW_COUNT;
  RETURN (v_rows > 0);
END;
$$;

REVOKE ALL ON FUNCTION public.cancel_telegram_auth_challenge(TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.cancel_telegram_auth_challenge(TEXT) TO service_role;

-- Hardened verify_telegram_auth_challenge (checks both linked telegram_user_id & synthetic account ban)
CREATE OR REPLACE FUNCTION public.verify_telegram_auth_challenge(
  p_code TEXT,
  p_telegram_user_id BIGINT,
  p_display_name TEXT,
  p_backup_code_hash TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_row RECORD;
  v_existing_uid UUID;
  v_is_banned BOOLEAN := FALSE;
  v_existing_name TEXT;
  v_clean_name TEXT;
  v_synth_email TEXT;
BEGIN
  IF p_code IS NULL OR p_code !~ '^auth_[a-f0-9]{32}$' THEN
    RETURN jsonb_build_object('status', 'invalid_or_expired');
  END IF;

  IF p_telegram_user_id IS NULL OR p_telegram_user_id <= 0 THEN
    RETURN jsonb_build_object('status', 'invalid_or_expired');
  END IF;

  IF p_backup_code_hash IS NULL OR char_length(p_backup_code_hash) <> 64 THEN
    RETURN jsonb_build_object('status', 'invalid_or_expired');
  END IF;

  SELECT id, status, expires_at
  INTO v_row
  FROM public.auth_challenges
  WHERE challenge_code = p_code
  FOR UPDATE;

  IF NOT FOUND OR v_row.status <> 'pending'::public.auth_challenge_status THEN
    RETURN jsonb_build_object('status', 'invalid_or_expired');
  END IF;

  IF v_row.expires_at <= now() THEN
    UPDATE public.auth_challenges
    SET status = 'expired'::public.auth_challenge_status
    WHERE id = v_row.id;
    RETURN jsonb_build_object('status', 'invalid_or_expired');
  END IF;

  -- Check existing account by telegram_user_id first, then synthetic tg email
  SELECT pa.id
  INTO v_existing_uid
  FROM public.private_accounts pa
  WHERE pa.telegram_user_id = p_telegram_user_id
  LIMIT 1;

  IF v_existing_uid IS NULL THEN
    v_synth_email := 'tg_' || p_telegram_user_id::text || '@telegram.bananada.app';
    SELECT pa.id
    INTO v_existing_uid
    FROM public.private_accounts pa
    JOIN auth.users u ON u.id = pa.id
    WHERE pa.email_normalized = v_synth_email
      AND COALESCE(u.raw_app_meta_data ->> 'auth_origin', '') = 'telegram_bot'
    LIMIT 1;
  END IF;

  IF v_existing_uid IS NOT NULL THEN
    SELECT COALESCE(umf.is_banned, FALSE)
    INTO v_is_banned
    FROM public.user_moderation_flags umf
    WHERE umf.user_id = v_existing_uid;

    IF COALESCE(v_is_banned, FALSE) THEN
      UPDATE public.auth_challenges
      SET status = 'expired'::public.auth_challenge_status
      WHERE id = v_row.id;
      RETURN jsonb_build_object('status', 'banned');
    END IF;

    SELECT pp.display_name
    INTO v_existing_name
    FROM public.public_profiles pp
    WHERE pp.id = v_existing_uid;
  END IF;

  v_clean_name := btrim(left(btrim(COALESCE(p_display_name, '')), 50));
  IF char_length(v_clean_name) < 2 THEN
    v_clean_name := 'Чайный путник';
  END IF;

  UPDATE public.auth_challenges
  SET status = 'verified'::public.auth_challenge_status,
      telegram_user_id = p_telegram_user_id,
      user_id = v_existing_uid,
      telegram_display_name = v_clean_name,
      backup_code_hash = p_backup_code_hash
  WHERE id = v_row.id;

  RETURN jsonb_build_object(
    'status', 'verified',
    'is_existing', (v_existing_uid IS NOT NULL),
    'display_name', COALESCE(v_existing_name, v_clean_name)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.verify_telegram_auth_challenge(TEXT, BIGINT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.verify_telegram_auth_challenge(TEXT, BIGINT, TEXT, TEXT) TO service_role;

-- Hardened consume_telegram_auth_challenge: re-verifies live telegram_user_id binding
-- so unlinking in the 5-minute window invalidates the challenge cleanly.
CREATE OR REPLACE FUNCTION public.consume_telegram_auth_challenge(
  p_code TEXT,
  p_poll_secret_hash TEXT,
  p_backup_code_hash TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_row RECORD;
  v_is_banned BOOLEAN := FALSE;
  v_next_attempts INT;
  v_live_uid UUID;
BEGIN
  IF p_code IS NULL OR p_code !~ '^auth_[a-f0-9]{32}$' THEN
    RETURN jsonb_build_object('status', 'invalid');
  END IF;

  IF p_poll_secret_hash IS NULL OR char_length(p_poll_secret_hash) <> 64 THEN
    RETURN jsonb_build_object('status', 'invalid');
  END IF;

  SELECT
    id,
    status,
    expires_at,
    poll_secret_hash,
    backup_code_hash,
    attempt_count,
    telegram_user_id,
    user_id,
    telegram_display_name
  INTO v_row
  FROM public.auth_challenges
  WHERE challenge_code = p_code
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('status', 'invalid');
  END IF;

  IF v_row.poll_secret_hash IS NULL OR v_row.poll_secret_hash <> p_poll_secret_hash THEN
    RETURN jsonb_build_object('status', 'invalid');
  END IF;

  IF v_row.expires_at <= now() THEN
    IF v_row.status IN ('pending'::public.auth_challenge_status, 'verified'::public.auth_challenge_status) THEN
      UPDATE public.auth_challenges
      SET status = 'expired'::public.auth_challenge_status
      WHERE id = v_row.id;
    END IF;
    RETURN jsonb_build_object('status', 'expired');
  END IF;

  IF v_row.status = 'pending'::public.auth_challenge_status THEN
    RETURN jsonb_build_object('status', 'pending');
  END IF;

  IF v_row.status <> 'verified'::public.auth_challenge_status OR v_row.telegram_user_id IS NULL THEN
    RETURN jsonb_build_object('status', 'invalid');
  END IF;

  IF p_backup_code_hash IS NOT NULL THEN
    IF v_row.attempt_count >= 5 THEN
      UPDATE public.auth_challenges
      SET status = 'expired'::public.auth_challenge_status
      WHERE id = v_row.id;
      RETURN jsonb_build_object('status', 'too_many_attempts');
    END IF;

    IF v_row.backup_code_hash IS NULL OR v_row.backup_code_hash <> p_backup_code_hash THEN
      v_next_attempts := v_row.attempt_count + 1;
      UPDATE public.auth_challenges
      SET attempt_count = v_next_attempts,
          status = CASE
            WHEN v_next_attempts >= 5 THEN 'expired'::public.auth_challenge_status
            ELSE status
          END
      WHERE id = v_row.id;

      IF v_next_attempts >= 5 THEN
        RETURN jsonb_build_object('status', 'too_many_attempts');
      END IF;
      RETURN jsonb_build_object(
        'status', 'wrong_code',
        'attempts_left', 5 - v_next_attempts
      );
    END IF;
  END IF;

  -- Re-check live account binding right at consumption time (prevents unlink/link TOCTOU)
  SELECT pa.id
  INTO v_live_uid
  FROM public.private_accounts pa
  WHERE pa.telegram_user_id = v_row.telegram_user_id
  LIMIT 1;

  IF v_row.user_id IS NOT NULL AND v_live_uid IS DISTINCT FROM v_row.user_id THEN
    -- Allow server-created synthetic Telegram-only account match even if unlinked earlier
    IF NOT EXISTS (
      SELECT 1
      FROM public.private_accounts pa
      JOIN auth.users u ON u.id = pa.id
      WHERE pa.id = v_row.user_id
        AND pa.email_normalized = ('tg_' || v_row.telegram_user_id::text || '@telegram.bananada.app')
        AND COALESCE(u.raw_app_meta_data ->> 'auth_origin', '') = 'telegram_bot'
    ) THEN
      UPDATE public.auth_challenges
      SET status = 'expired'::public.auth_challenge_status
      WHERE id = v_row.id;
      RETURN jsonb_build_object('status', 'expired');
    END IF;
    v_live_uid := v_row.user_id;
  END IF;

  IF v_live_uid IS NOT NULL THEN
    SELECT COALESCE(umf.is_banned, FALSE)
    INTO v_is_banned
    FROM public.user_moderation_flags umf
    WHERE umf.user_id = v_live_uid;

    IF COALESCE(v_is_banned, FALSE) THEN
      UPDATE public.auth_challenges
      SET status = 'expired'::public.auth_challenge_status
      WHERE id = v_row.id;
      RETURN jsonb_build_object('status', 'banned');
    END IF;
  END IF;

  UPDATE public.auth_challenges
  SET status = 'consumed'::public.auth_challenge_status,
      consumed_at = now()
  WHERE id = v_row.id;

  RETURN jsonb_build_object(
    'status', 'consumed',
    'telegram_user_id', v_row.telegram_user_id,
    'existing_user_id', v_live_uid,
    'telegram_display_name', COALESCE(v_row.telegram_display_name, 'Чайный путник')
  );
END;
$$;

REVOKE ALL ON FUNCTION public.consume_telegram_auth_challenge(TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.consume_telegram_auth_challenge(TEXT, TEXT, TEXT) TO service_role;

-- ============================================================================
-- SECTION 4: P1-2 Harden `unlink_my_telegram()` Against Ban Evasion & Lockout
-- ============================================================================

CREATE OR REPLACE FUNCTION public.unlink_my_telegram()
RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_uid UUID := (SELECT auth.uid());
  v_email TEXT;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF private.is_current_user_banned() THEN
    RAISE EXCEPTION 'Account is banned' USING ERRCODE = '42501';
  END IF;

  SELECT email_normalized
  INTO v_email
  FROM public.private_accounts
  WHERE id = v_uid;

  -- Prevent Telegram-only accounts from unlinking their sole authentication method
  IF v_email IS NOT NULL AND v_email LIKE '%@telegram.bananada.app' THEN
    RAISE EXCEPTION 'Telegram-only accounts cannot unlink Telegram' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.private_accounts
  SET telegram_user_id = NULL,
      updated_at = now()
  WHERE id = v_uid;

  -- Revoke all pending/verified link and login tokens for this user
  UPDATE public.auth_challenges
  SET status = 'expired'::public.auth_challenge_status
  WHERE user_id = v_uid
    AND status IN ('pending'::public.auth_challenge_status, 'verified'::public.auth_challenge_status);

  RETURN jsonb_build_object('ok', TRUE);
END;
$$;

REVOKE ALL ON FUNCTION public.unlink_my_telegram() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.unlink_my_telegram() TO authenticated, service_role;

-- ============================================================================
-- SECTION 5: P1-3 Trigram Indexes & Fast `search_points` + P2 OSM Importer Fix
-- ============================================================================

CREATE INDEX IF NOT EXISTS points_description_trgm_idx
  ON public.points USING gin (description gin_trgm_ops)
  WHERE description IS NOT NULL AND is_deleted = FALSE AND is_quarantined = FALSE;

CREATE INDEX IF NOT EXISTS tea_caches_shelf_venue_trgm_idx
  ON public.tea_caches USING gin (shelf_venue_name gin_trgm_ops)
  WHERE shelf_venue_name IS NOT NULL;

CREATE OR REPLACE FUNCTION public.search_points(
  p_query TEXT,
  p_lat DOUBLE PRECISION DEFAULT NULL,
  p_lng DOUBLE PRECISION DEFAULT NULL,
  p_limit INT DEFAULT 25
)
RETURNS TABLE (
  id UUID,
  point_type public.point_type,
  visibility public.point_visibility,
  editorial_status public.editorial_status,
  is_partner BOOLEAN,
  partner_tier public.partner_tier,
  title TEXT,
  lng DOUBLE PRECISION,
  lat DOUBLE PRECISION,
  is_osm_raw BOOLEAN,
  has_alert BOOLEAN,
  latest_ppm INTEGER,
  heat_level public.heat_level,
  cache_status public.cache_status,
  cache_format public.cache_format,
  cache_radius_meters INTEGER,
  updated_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_uid UUID := (SELECT auth.uid());
  v_is_mod BOOLEAN := FALSE;
  v_has_club BOOLEAN := FALSE;
  v_clean TEXT;
  v_escaped TEXT;
  v_pattern TEXT;
  v_prefix TEXT;
  v_limit INT := LEAST(GREATEST(COALESCE(p_limit, 25), 1), 50);
  v_has_origin BOOLEAN := FALSE;
  v_origin geography(Point, 4326);
BEGIN
  v_clean := left(btrim(COALESCE(p_query, '')), 80);
  IF char_length(v_clean) < 2 THEN
    RETURN;
  END IF;

  v_escaped := replace(replace(replace(v_clean, '\', '\\'), '%', '\%'), '_', '\_');
  v_pattern := '%' || v_escaped || '%';
  v_prefix := v_escaped || '%';

  IF p_lat IS NOT NULL AND p_lng IS NOT NULL
     AND (p_lat BETWEEN -90.0 AND 90.0)
     AND (p_lng BETWEEN -180.0 AND 180.0) THEN
    v_has_origin := TRUE;
    v_origin := ST_SetSRID(ST_MakePoint(p_lng, p_lat), 4326)::geography;
  END IF;

  IF v_uid IS NOT NULL THEN
    v_is_mod := private.is_current_user_moderator();
    v_has_club := private.has_club_access();
  END IF;

  -- Separate 2-char prefix branch avoids wide Seq Scan on short queries from anon
  IF char_length(v_clean) = 2 THEN
    RETURN QUERY
    SELECT
      p.id,
      p.point_type,
      p.visibility,
      p.editorial_status,
      p.is_partner,
      p.partner_tier,
      p.title,
      ST_X(COALESCE(tc.display_location, p.location)::geometry) AS lng,
      ST_Y(COALESCE(tc.display_location, p.location)::geometry) AS lat,
      (
        p.osm_id IS NOT NULL
        AND p.confirmations_count = 0
        AND spr.latest_measured_at IS NULL
      ) AS is_osm_raw,
      COALESCE(spr.has_contamination_alert, FALSE) AS has_alert,
      spr.latest_ppm::INTEGER AS latest_ppm,
      sp.heat_level,
      tc.cache_status,
      tc.cache_format,
      tc.radius_meters AS cache_radius_meters,
      p.updated_at
    FROM public.points p
    LEFT JOIN public.user_moderation_flags umf ON umf.user_id = p.author_id
    LEFT JOIN public.spot_details sp ON sp.point_id = p.id
    LEFT JOIN public.spring_details spr ON spr.point_id = p.id
    LEFT JOIN public.tea_caches tc ON tc.point_id = p.id
    WHERE p.is_deleted = FALSE
      AND p.is_quarantined = FALSE
      AND p.title ILIKE v_prefix ESCAPE '\'
      AND (
        (p.visibility = 'private'::public.point_visibility AND v_uid IS NOT NULL AND p.author_id = v_uid)
        OR (
          p.visibility = 'public'::public.point_visibility
          AND (
            p.author_id IS NULL
            OR (v_uid IS NOT NULL AND p.author_id = v_uid)
            OR v_is_mod
            OR (COALESCE(umf.is_shadowbanned, FALSE) = FALSE AND COALESCE(umf.is_banned, FALSE) = FALSE)
          )
        )
        OR (
          p.visibility = 'club_only'::public.point_visibility
          AND v_uid IS NOT NULL
          AND (
            p.author_id = v_uid
            OR (
              v_has_club
              AND (
                p.author_id IS NULL
                OR v_is_mod
                OR (COALESCE(umf.is_shadowbanned, FALSE) = FALSE AND COALESCE(umf.is_banned, FALSE) = FALSE)
              )
            )
          )
        )
        OR (
          p.visibility = 'friends_only'::public.point_visibility
          AND v_uid IS NOT NULL
          AND p.author_id = v_uid
        )
      )
      AND (
        p.point_type <> 'cache'::public.point_type
        OR (
          tc.point_id IS NOT NULL
          AND tc.approved_by_moderator = TRUE
          AND tc.cache_status IN (
            'active'::public.cache_status,
            'stale'::public.cache_status,
            'needs_check'::public.cache_status
          )
        )
      )
    ORDER BY
      (p.editorial_status = 'verified_by_8cha'::public.editorial_status) DESC,
      (p.osm_id IS NULL) DESC,
      CASE
        WHEN v_has_origin THEN ST_Distance(COALESCE(tc.display_location, p.location), v_origin)
        ELSE 0.0
      END ASC,
      p.confirmations_count DESC,
      p.updated_at DESC
    LIMIT v_limit;
    RETURN;
  END IF;

  -- >= 3 chars: GIN trigram indexed candidate union across title, description & tea shelf venue
  RETURN QUERY
  WITH candidate_ids AS (
    SELECT p1.id FROM public.points p1
    WHERE p1.is_deleted = FALSE AND p1.is_quarantined = FALSE
      AND p1.title ILIKE v_pattern ESCAPE '\'
    UNION
    SELECT p2.id FROM public.points p2
    WHERE p2.is_deleted = FALSE AND p2.is_quarantined = FALSE
      AND p2.description IS NOT NULL
      AND p2.description ILIKE v_pattern ESCAPE '\'
    UNION
    SELECT tc3.point_id FROM public.tea_caches tc3
    WHERE tc3.shelf_venue_name IS NOT NULL
      AND tc3.shelf_venue_name ILIKE v_pattern ESCAPE '\'
  )
  SELECT
    p.id,
    p.point_type,
    p.visibility,
    p.editorial_status,
    p.is_partner,
    p.partner_tier,
    p.title,
    ST_X(COALESCE(tc.display_location, p.location)::geometry) AS lng,
    ST_Y(COALESCE(tc.display_location, p.location)::geometry) AS lat,
    (
      p.osm_id IS NOT NULL
      AND p.confirmations_count = 0
      AND spr.latest_measured_at IS NULL
    ) AS is_osm_raw,
    COALESCE(spr.has_contamination_alert, FALSE) AS has_alert,
    spr.latest_ppm::INTEGER AS latest_ppm,
    sp.heat_level,
    tc.cache_status,
    tc.cache_format,
    tc.radius_meters AS cache_radius_meters,
    p.updated_at
  FROM candidate_ids c
  JOIN public.points p ON p.id = c.id
  LEFT JOIN public.user_moderation_flags umf ON umf.user_id = p.author_id
  LEFT JOIN public.spot_details sp ON sp.point_id = p.id
  LEFT JOIN public.spring_details spr ON spr.point_id = p.id
  LEFT JOIN public.tea_caches tc ON tc.point_id = p.id
  WHERE p.is_deleted = FALSE
    AND p.is_quarantined = FALSE
    AND (
      (p.visibility = 'private'::public.point_visibility AND v_uid IS NOT NULL AND p.author_id = v_uid)
      OR (
        p.visibility = 'public'::public.point_visibility
        AND (
          p.author_id IS NULL
          OR (v_uid IS NOT NULL AND p.author_id = v_uid)
          OR v_is_mod
          OR (COALESCE(umf.is_shadowbanned, FALSE) = FALSE AND COALESCE(umf.is_banned, FALSE) = FALSE)
        )
      )
      OR (
        p.visibility = 'club_only'::public.point_visibility
        AND v_uid IS NOT NULL
        AND (
          p.author_id = v_uid
          OR (
            v_has_club
            AND (
              p.author_id IS NULL
              OR v_is_mod
              OR (COALESCE(umf.is_shadowbanned, FALSE) = FALSE AND COALESCE(umf.is_banned, FALSE) = FALSE)
            )
          )
        )
      )
      OR (
        p.visibility = 'friends_only'::public.point_visibility
        AND v_uid IS NOT NULL
        AND p.author_id = v_uid
      )
    )
    AND (
      p.point_type <> 'cache'::public.point_type
      OR (
        tc.point_id IS NOT NULL
        AND tc.approved_by_moderator = TRUE
        AND tc.cache_status IN (
          'active'::public.cache_status,
          'stale'::public.cache_status,
          'needs_check'::public.cache_status
        )
      )
    )
  ORDER BY
    (p.title ILIKE v_prefix ESCAPE '\') DESC,
    (p.editorial_status = 'verified_by_8cha'::public.editorial_status) DESC,
    (p.osm_id IS NULL) DESC,
    CASE
      WHEN v_has_origin THEN ST_Distance(COALESCE(tc.display_location, p.location), v_origin)
      ELSE 0.0
    END ASC,
    p.confirmations_count DESC,
    p.updated_at DESC
  LIMIT v_limit;
END;
$$;

REVOKE ALL ON FUNCTION public.search_points(TEXT, DOUBLE PRECISION, DOUBLE PRECISION, INT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.search_points(TEXT, DOUBLE PRECISION, DOUBLE PRECISION, INT) TO anon, authenticated, service_role;

-- P2: Clean trim before length check + Chukotka eastern longitude support in OSM batch importer
CREATE OR REPLACE FUNCTION public.import_osm_springs_batch(
  p_items JSONB
)
RETURNS INT
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_item JSONB;
  v_osm_id TEXT;
  v_title TEXT;
  v_desc TEXT;
  v_lat DOUBLE PRECISION;
  v_lng DOUBLE PRECISION;
  v_ses public.ses_status;
  v_point_id UUID;
  v_inserted INT := 0;
BEGIN
  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' THEN
    RETURN 0;
  END IF;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
  LOOP
    v_osm_id := btrim(left(btrim(COALESCE(v_item->>'osm_id', '')), 64));
    v_title := btrim(left(btrim(COALESCE(v_item->>'title', '')), 120));
    v_desc := NULLIF(btrim(left(btrim(COALESCE(v_item->>'description', '')), 2000)), '');

    IF char_length(v_osm_id) < 3 OR char_length(v_title) < 2 THEN
      CONTINUE;
    END IF;

    BEGIN
      v_lat := (v_item->>'lat')::DOUBLE PRECISION;
      v_lng := (v_item->>'lng')::DOUBLE PRECISION;
    EXCEPTION WHEN OTHERS THEN
      CONTINUE;
    END;

    IF v_lat IS NULL OR v_lng IS NULL
       OR NOT (v_lat BETWEEN 35.0 AND 82.0)
       OR NOT ((v_lng BETWEEN 19.0 AND 180.0) OR (v_lng BETWEEN -180.0 AND -168.0)) THEN
      CONTINUE;
    END IF;

    v_ses := CASE (v_item->>'ses_status')
      WHEN 'official_potable' THEN 'official_potable'::public.ses_status
      WHEN 'prohibited_sign' THEN 'prohibited_sign'::public.ses_status
      ELSE 'unknown'::public.ses_status
    END;

    v_point_id := NULL;
    INSERT INTO public.points (
      author_id,
      point_type,
      visibility,
      title,
      description,
      location,
      osm_id
    )
    VALUES (
      NULL,
      'spring'::public.point_type,
      'public'::public.point_visibility,
      v_title,
      v_desc,
      ST_SetSRID(ST_MakePoint(v_lng, v_lat), 4326)::geography,
      v_osm_id
    )
    ON CONFLICT (osm_id) DO NOTHING
    RETURNING id INTO v_point_id;

    IF v_point_id IS NOT NULL THEN
      INSERT INTO public.spring_details (point_id, ses_status)
      VALUES (v_point_id, v_ses)
      ON CONFLICT (point_id) DO NOTHING;

      v_inserted := v_inserted + 1;
    END IF;
  END LOOP;

  RETURN v_inserted;
END;
$$;

REVOKE ALL ON FUNCTION public.import_osm_springs_batch(JSONB) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.import_osm_springs_batch(JSONB) TO service_role;
