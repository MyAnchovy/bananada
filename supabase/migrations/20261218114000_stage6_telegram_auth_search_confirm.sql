-- ============================================================================
-- Migration 11: Stage 6 Telegram Auth Challenges, Full-DB Search,
--               Point Confirmation Flag & OSM Bulk Springs Importer
-- App: «Бананада» (от «Восьмой чаши»)
-- ============================================================================

SET search_path = public, extensions;

-- ============================================================================
-- SECTION 1: Hardened Telegram Auth Challenge Columns & Atomic RPCs
-- ============================================================================

ALTER TABLE public.auth_challenges
  ADD COLUMN IF NOT EXISTS attempt_count INT NOT NULL DEFAULT 0
    CONSTRAINT auth_challenges_attempt_count_nonneg CHECK (attempt_count >= 0),
  ADD COLUMN IF NOT EXISTS telegram_display_name TEXT
    CONSTRAINT auth_challenges_tg_name_len CHECK (
      telegram_display_name IS NULL OR char_length(telegram_display_name) <= 80
    ),
  ADD COLUMN IF NOT EXISTS poll_secret_hash TEXT
    CONSTRAINT auth_challenges_poll_secret_len CHECK (
      poll_secret_hash IS NULL OR char_length(poll_secret_hash) <= 128
    );

-- Index for cleaning up or throttling recent auth challenges
CREATE INDEX IF NOT EXISTS auth_challenges_created_at_idx
  ON public.auth_challenges (created_at DESC);

-- 1.1 Atomic service_role-only RPC invoked by `telegram-bot` on `/start auth_<32-hex>`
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

  -- Check if this Telegram user is already linked to an existing account
  SELECT pa.id
  INTO v_existing_uid
  FROM public.private_accounts pa
  WHERE pa.telegram_user_id = p_telegram_user_id
  LIMIT 1;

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

  v_clean_name := left(btrim(COALESCE(p_display_name, '')), 50);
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

-- 1.2 Atomic service_role-only RPC invoked by `telegram-auth` on poll / verify_code
-- Enforces originating device binding via `p_poll_secret_hash` and brute-force cap (max 5 tries).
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

  -- Strictly bind polling & redemption to the originating device secret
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

  -- Optional 6-digit backup code verification with 5-attempt lockout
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

  -- Re-check ban status right before issuing session
  IF v_row.user_id IS NOT NULL THEN
    SELECT COALESCE(umf.is_banned, FALSE)
    INTO v_is_banned
    FROM public.user_moderation_flags umf
    WHERE umf.user_id = v_row.user_id;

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
    'existing_user_id', v_row.user_id,
    'telegram_display_name', COALESCE(v_row.telegram_display_name, 'Чайный путник')
  );
END;
$$;

REVOKE ALL ON FUNCTION public.consume_telegram_auth_challenge(TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.consume_telegram_auth_challenge(TEXT, TEXT, TEXT) TO service_role;

-- ============================================================================
-- SECTION 2: Full-Database Hybrid Point Search RPC (`public.search_points`)
-- ============================================================================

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

  -- Escape LIKE metacharacters safely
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
    AND (
      p.title ILIKE v_pattern ESCAPE '\'
      OR (p.description IS NOT NULL AND p.description ILIKE v_pattern ESCAPE '\')
      OR (tc.shelf_venue_name IS NOT NULL AND tc.shelf_venue_name ILIKE v_pattern ESCAPE '\')
    )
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

-- ============================================================================
-- SECTION 3: Extend `get_point_detail` with `is_confirmed_by_me`
-- ============================================================================

CREATE OR REPLACE FUNCTION public.get_point_detail(
  p_point_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_uid UUID := (SELECT auth.uid());
  v_is_mod BOOLEAN := FALSE;
  v_point JSONB;
  v_spot_details JSONB;
  v_spring_details JSONB;
  v_tea_cache JSONB;
  v_cache_finds JSONB;
  v_photos JSONB;
  v_measurements JSONB;
  v_tea_reviews JSONB;
  v_checkins JSONB;
  v_comments JSONB;
BEGIN
  IF p_point_id IS NULL THEN
    RETURN NULL;
  END IF;

  IF NOT private.is_point_visible_to_caller(p_point_id) THEN
    RETURN NULL;
  END IF;

  IF v_uid IS NOT NULL THEN
    v_is_mod := private.is_current_user_moderator();
  END IF;

  -- 1. Core point payload (now includes `is_confirmed_by_me` for self-moderation UI)
  SELECT jsonb_build_object(
    'id', p.id,
    'point_type', p.point_type,
    'visibility', p.visibility,
    'editorial_status', p.editorial_status,
    'is_partner', p.is_partner,
    'partner_tier', p.partner_tier,
    'title', p.title,
    'description', p.description,
    'lng', ST_X(COALESCE(tc.display_location, p.location)::geometry),
    'lat', ST_Y(COALESCE(tc.display_location, p.location)::geometry),
    'is_osm_raw', (
      p.osm_id IS NOT NULL
      AND p.confirmations_count = 0
      AND spr.latest_measured_at IS NULL
    ),
    'confirmations_count', p.confirmations_count,
    'is_confirmed_by_me', (
      v_uid IS NOT NULL AND EXISTS (
        SELECT 1
        FROM public.point_confirmations pc
        WHERE pc.point_id = p.id
          AND pc.user_id = v_uid
      )
    ),
    'created_at', p.created_at,
    'updated_at', p.updated_at,
    'author_id', p.author_id,
    'author_name', author.display_name,
    'author_trust', author.trust_level,
    'is_mine', (v_uid IS NOT NULL AND p.author_id = v_uid)
  )
  INTO v_point
  FROM public.points p
  LEFT JOIN public.public_profiles author ON author.id = p.author_id
  LEFT JOIN public.spring_details spr ON spr.point_id = p.id
  LEFT JOIN public.tea_caches tc ON tc.point_id = p.id
  WHERE p.id = p_point_id
    AND (p.is_deleted = FALSE OR v_is_mod);

  IF v_point IS NULL THEN
    RETURN NULL;
  END IF;

  -- 2. Spot details
  SELECT to_jsonb(sd)
  INTO v_spot_details
  FROM public.spot_details sd
  WHERE sd.point_id = p_point_id;

  -- 3. Spring details
  SELECT to_jsonb(spr)
  INTO v_spring_details
  FROM public.spring_details spr
  WHERE spr.point_id = p_point_id;

  -- 4. Tea cache (safe public columns only, strictly excludes tea_cache_secrets)
  SELECT jsonb_build_object(
    'point_id', tc.point_id,
    'radius_meters', tc.radius_meters,
    'cache_mode', tc.cache_mode,
    'cache_format', tc.cache_format,
    'cache_status', tc.cache_status,
    'is_surprise', tc.is_surprise,
    'public_content_desc', tc.public_content_desc,
    'hint_text', tc.hint_text,
    'shelf_venue_name', tc.shelf_venue_name,
    'shelf_venue_address', tc.shelf_venue_address,
    'shelf_hours', tc.shelf_hours,
    'last_verified_at', tc.last_verified_at,
    'approved_by_moderator', tc.approved_by_moderator,
    'not_found_count', tc.not_found_count,
    'updated_at', tc.updated_at
  )
  INTO v_tea_cache
  FROM public.tea_caches tc
  WHERE tc.point_id = p_point_id;

  -- 4b. Tea cache finds log (limit 30, newest first)
  SELECT COALESCE(
    jsonb_agg(sub.obj ORDER BY sub.created_at DESC),
    '[]'::jsonb
  )
  INTO v_cache_finds
  FROM (
    SELECT
      cf.created_at,
      jsonb_build_object(
        'id', cf.id,
        'cache_id', cf.cache_id,
        'finder_id', cf.finder_id,
        'finder_name', pp.display_name,
        'finder_trust', pp.trust_level,
        'is_mine', (v_uid IS NOT NULL AND cf.finder_id = v_uid),
        'action_type', cf.action_type,
        'note', cf.note,
        'photo_thumb_path', cf.photo_thumb_path,
        'photo_full_path', cf.photo_full_path,
        'created_at', cf.created_at
      ) AS obj
    FROM public.cache_finds cf
    LEFT JOIN public.public_profiles pp ON pp.id = cf.finder_id
    LEFT JOIN public.user_moderation_flags umf ON umf.user_id = cf.finder_id
    WHERE cf.cache_id = p_point_id
      AND cf.is_deleted = FALSE
      AND (
        v_is_mod
        OR (v_uid IS NOT NULL AND cf.finder_id = v_uid)
        OR (
          COALESCE(umf.is_shadowbanned, FALSE) = FALSE
          AND COALESCE(umf.is_banned, FALSE) = FALSE
        )
      )
    ORDER BY cf.created_at DESC
    LIMIT 30
  ) sub;

  -- 5. Visible photos
  SELECT COALESCE(
    jsonb_agg(sub.obj ORDER BY sub.sort_order ASC, sub.created_at ASC),
    '[]'::jsonb
  )
  INTO v_photos
  FROM (
    SELECT
      ph.sort_order,
      ph.created_at,
      jsonb_build_object(
        'id', ph.id,
        'point_id', ph.point_id,
        'author_id', ph.author_id,
        'author_name', pp.display_name,
        'author_trust', pp.trust_level,
        'is_mine', (v_uid IS NOT NULL AND ph.author_id = v_uid),
        'thumb_path', ph.thumb_path,
        'full_path', ph.full_path,
        'sort_order', ph.sort_order,
        'is_approved', ph.is_approved,
        'created_at', ph.created_at
      ) AS obj
    FROM public.point_photos ph
    LEFT JOIN public.public_profiles pp ON pp.id = ph.author_id
    LEFT JOIN public.user_moderation_flags umf ON umf.user_id = ph.author_id
    WHERE ph.point_id = p_point_id
      AND ph.is_deleted = FALSE
      AND (
        v_is_mod
        OR (v_uid IS NOT NULL AND ph.author_id = v_uid)
        OR (
          ph.is_approved = TRUE
          AND COALESCE(umf.is_shadowbanned, FALSE) = FALSE
          AND COALESCE(umf.is_banned, FALSE) = FALSE
        )
      )
    ORDER BY ph.sort_order ASC, ph.created_at ASC
    LIMIT 20
  ) sub;

  -- 6. Visible spring measurements
  SELECT COALESCE(
    jsonb_agg(sub.obj ORDER BY sub.created_at DESC),
    '[]'::jsonb
  )
  INTO v_measurements
  FROM (
    SELECT
      sm.created_at,
      jsonb_build_object(
        'id', sm.id,
        'point_id', sm.point_id,
        'author_id', sm.author_id,
        'author_name', pp.display_name,
        'author_trust', pp.trust_level,
        'is_mine', (v_uid IS NOT NULL AND sm.author_id = v_uid),
        'ppm', sm.ppm,
        'ph', sm.ph,
        'taste_tags', sm.taste_tags,
        'notes', sm.notes,
        'is_outlier', sm.is_outlier,
        'created_at', sm.created_at
      ) AS obj
    FROM public.spring_measurements sm
    LEFT JOIN public.public_profiles pp ON pp.id = sm.author_id
    LEFT JOIN public.user_moderation_flags umf ON umf.user_id = sm.author_id
    WHERE sm.point_id = p_point_id
      AND sm.is_deleted = FALSE
      AND (
        v_is_mod
        OR (v_uid IS NOT NULL AND sm.author_id = v_uid)
        OR (
          COALESCE(umf.is_shadowbanned, FALSE) = FALSE
          AND COALESCE(umf.is_banned, FALSE) = FALSE
        )
      )
    ORDER BY sm.created_at DESC
    LIMIT 30
  ) sub;

  -- 7. Visible spring tea reviews
  SELECT COALESCE(
    jsonb_agg(sub.obj ORDER BY sub.created_at DESC),
    '[]'::jsonb
  )
  INTO v_tea_reviews
  FROM (
    SELECT
      r.created_at,
      jsonb_build_object(
        'id', r.id,
        'point_id', r.point_id,
        'author_id', r.author_id,
        'author_name', pp.display_name,
        'author_trust', pp.trust_level,
        'is_mine', (v_uid IS NOT NULL AND r.author_id = v_uid),
        'tea_category', r.tea_category,
        'tea_name', r.tea_name,
        'rating', r.rating,
        'notes', r.notes,
        'created_at', r.created_at
      ) AS obj
    FROM public.spring_tea_reviews r
    LEFT JOIN public.public_profiles pp ON pp.id = r.author_id
    LEFT JOIN public.user_moderation_flags umf ON umf.user_id = r.author_id
    WHERE r.point_id = p_point_id
      AND r.is_deleted = FALSE
      AND (
        v_is_mod
        OR (v_uid IS NOT NULL AND r.author_id = v_uid)
        OR (
          COALESCE(umf.is_shadowbanned, FALSE) = FALSE
          AND COALESCE(umf.is_banned, FALSE) = FALSE
        )
      )
    ORDER BY r.created_at DESC
    LIMIT 50
  ) sub;

  -- 8. Visible spot check-ins (strictly date-only, never exposes created_at)
  SELECT COALESCE(
    jsonb_agg(sub.obj ORDER BY sub.checked_date DESC, sub.id DESC),
    '[]'::jsonb
  )
  INTO v_checkins
  FROM (
    SELECT
      sc.checked_date,
      sc.id,
      jsonb_build_object(
        'id', sc.id,
        'point_id', sc.point_id,
        'author_id', sc.author_id,
        'author_name', pp.display_name,
        'author_trust', pp.trust_level,
        'is_mine', (v_uid IS NOT NULL AND sc.author_id = v_uid),
        'tea_name', sc.tea_name,
        'notes', sc.notes,
        'photo_thumb_path', sc.photo_thumb_path,
        'photo_full_path', sc.photo_full_path,
        'checked_date', sc.checked_date
      ) AS obj
    FROM public.spot_checkins sc
    LEFT JOIN public.public_profiles pp ON pp.id = sc.author_id
    LEFT JOIN public.user_moderation_flags umf ON umf.user_id = sc.author_id
    WHERE sc.point_id = p_point_id
      AND sc.is_deleted = FALSE
      AND (
        v_is_mod
        OR (v_uid IS NOT NULL AND sc.author_id = v_uid)
        OR (
          COALESCE(umf.is_shadowbanned, FALSE) = FALSE
          AND COALESCE(umf.is_banned, FALSE) = FALSE
        )
      )
    ORDER BY sc.checked_date DESC, sc.id DESC
    LIMIT 30
  ) sub;

  -- 9. Visible comments
  SELECT COALESCE(
    jsonb_agg(sub.obj ORDER BY sub.created_at ASC),
    '[]'::jsonb
  )
  INTO v_comments
  FROM (
    SELECT
      c.created_at,
      jsonb_build_object(
        'id', c.id,
        'point_id', c.point_id,
        'author_id', c.author_id,
        'author_name', pp.display_name,
        'author_trust', pp.trust_level,
        'is_mine', (v_uid IS NOT NULL AND c.author_id = v_uid),
        'body', c.body,
        'is_quarantined', c.is_quarantined,
        'created_at', c.created_at,
        'updated_at', c.updated_at
      ) AS obj
    FROM public.comments c
    LEFT JOIN public.public_profiles pp ON pp.id = c.author_id
    LEFT JOIN public.user_moderation_flags umf ON umf.user_id = c.author_id
    WHERE c.point_id = p_point_id
      AND c.is_deleted = FALSE
      AND (
        v_is_mod
        OR (v_uid IS NOT NULL AND c.author_id = v_uid)
        OR (
          c.is_quarantined = FALSE
          AND COALESCE(umf.is_shadowbanned, FALSE) = FALSE
          AND COALESCE(umf.is_banned, FALSE) = FALSE
        )
      )
    ORDER BY c.created_at ASC
    LIMIT 50
  ) sub;

  RETURN jsonb_build_object(
    'point', v_point,
    'spot_details', v_spot_details,
    'spring_details', v_spring_details,
    'tea_cache', v_tea_cache,
    'cache_finds', v_cache_finds,
    'photos', v_photos,
    'measurements', v_measurements,
    'tea_reviews', v_tea_reviews,
    'checkins', v_checkins,
    'comments', v_comments
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_point_detail(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_point_detail(UUID) TO anon, authenticated, service_role;

-- ============================================================================
-- SECTION 4: Service-Role-Only Idempotent OSM Springs Batch Importer
-- ============================================================================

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
    v_osm_id := left(btrim(COALESCE(v_item->>'osm_id', '')), 64);
    v_title := left(btrim(COALESCE(v_item->>'title', '')), 120);
    v_desc := NULLIF(left(btrim(COALESCE(v_item->>'description', '')), 2000), '');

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
       OR NOT (v_lng BETWEEN 19.0 AND 180.0) THEN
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

-- ============================================================================
-- SECTION 5: Default In-App Update URL in `app_config`
-- ============================================================================

UPDATE public.app_config
SET update_url = COALESCE(update_url, 'https://t.me/eighthbowltea'),
    updated_at = now()
WHERE id = 1
  AND update_url IS NULL;
