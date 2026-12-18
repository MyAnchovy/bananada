-- ============================================================================
-- Migration 09: Stage 5 Tea Cache Finds, Moderation Queue RPCs,
--               Telegram Account Linking & Notification Deduplication
-- App: «Бананада» (от «Восьмой чаши»)
-- ============================================================================

SET search_path = public, extensions;

-- ============================================================================
-- SECTION 1: Internal Notification Deduplication (Unexposed `private` schema)
-- Prevents replay / duplicate Telegram alerts per entity event.
-- ============================================================================

CREATE TABLE IF NOT EXISTS private.telegram_notification_events (
  event_key TEXT PRIMARY KEY
    CONSTRAINT tg_notif_event_key_len CHECK (char_length(btrim(event_key)) BETWEEN 3 AND 200),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS tg_notif_events_created_idx
  ON private.telegram_notification_events (created_at DESC);

REVOKE ALL ON TABLE private.telegram_notification_events FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE private.telegram_notification_events TO service_role;

-- Service-role-ONLY atomic notification deduplication RPC
CREATE OR REPLACE FUNCTION public.claim_telegram_notification(
  p_event_key TEXT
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
  IF p_event_key IS NULL OR char_length(btrim(p_event_key)) < 3 THEN
    RETURN FALSE;
  END IF;

  INSERT INTO private.telegram_notification_events (event_key)
  VALUES (btrim(p_event_key))
  ON CONFLICT (event_key) DO NOTHING;

  GET DIAGNOSTICS v_rows = ROW_COUNT;
  RETURN (v_rows > 0);
END;
$$;

REVOKE ALL ON FUNCTION public.claim_telegram_notification(TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_telegram_notification(TEXT) TO service_role;

-- ============================================================================
-- SECTION 2: Extend get_point_detail() with cache_finds & not_found_count
-- Preserves exact security boundary: tea_cache_secrets is NEVER returned here.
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

  -- 1. Core point payload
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
-- SECTION 3: In-App Moderation Queue & Report Resolution RPCs (Keeper/Admin)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.get_moderation_queue()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_uid UUID := (SELECT auth.uid());
  v_pending_caches JSONB;
  v_open_reports JSONB;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF NOT private.is_current_user_moderator() THEN
    RAISE EXCEPTION 'Forbidden: moderator privileges required' USING ERRCODE = '42501';
  END IF;

  SELECT COALESCE(
    jsonb_agg(sub.obj ORDER BY sub.priority ASC, sub.created_at DESC),
    '[]'::jsonb
  )
  INTO v_pending_caches
  FROM (
    SELECT
      CASE WHEN tc.cache_status = 'emergency_hidden'::public.cache_status THEN 0 ELSE 1 END AS priority,
      p.created_at,
      jsonb_build_object(
        'point_id', p.id,
        'title', p.title,
        'description', p.description,
        'visibility', p.visibility,
        'cache_mode', tc.cache_mode,
        'cache_format', tc.cache_format,
        'cache_status', tc.cache_status,
        'radius_meters', tc.radius_meters,
        'is_surprise', tc.is_surprise,
        'public_content_desc', tc.public_content_desc,
        'hint_text', tc.hint_text,
        'shelf_venue_name', tc.shelf_venue_name,
        'shelf_venue_address', tc.shelf_venue_address,
        'shelf_hours', tc.shelf_hours,
        'display_lat', ST_Y(tc.display_location::geometry),
        'display_lng', ST_X(tc.display_location::geometry),
        'exact_lat', ST_Y(tcs.exact_location::geometry),
        'exact_lng', ST_X(tcs.exact_location::geometry),
        'moderator_content_photo_path', tcs.moderator_content_photo_path,
        'author_id', p.author_id,
        'author_name', pp.display_name,
        'author_trust', pp.trust_level,
        'created_at', p.created_at,
        'photos', COALESCE(
          (
            SELECT jsonb_agg(
              jsonb_build_object(
                'id', ph.id,
                'thumb_path', ph.thumb_path,
                'full_path', ph.full_path
              )
              ORDER BY ph.sort_order ASC, ph.created_at ASC
            )
            FROM public.point_photos ph
            WHERE ph.point_id = p.id AND ph.is_deleted = FALSE
          ),
          '[]'::jsonb
        )
      ) AS obj
    FROM public.tea_caches tc
    JOIN public.points p ON p.id = tc.point_id
    LEFT JOIN public.tea_cache_secrets tcs ON tcs.cache_id = tc.point_id
    LEFT JOIN public.public_profiles pp ON pp.id = p.author_id
    WHERE p.is_deleted = FALSE
      AND tc.cache_status IN (
        'pending_moderation'::public.cache_status,
        'emergency_hidden'::public.cache_status
      )
    ORDER BY priority ASC, p.created_at DESC
    LIMIT 50
  ) sub;

  SELECT COALESCE(
    jsonb_agg(sub.obj ORDER BY sub.is_emergency_suspicious DESC, sub.created_at DESC),
    '[]'::jsonb
  )
  INTO v_open_reports
  FROM (
    SELECT
      r.is_emergency_suspicious,
      r.created_at,
      jsonb_build_object(
        'id', r.id,
        'target_type', r.target_type,
        'target_id', r.target_id,
        'reason', r.reason,
        'details', r.details,
        'is_emergency_suspicious', r.is_emergency_suspicious,
        'weight', r.weight,
        'reporter_name', COALESCE(rep.display_name, 'Гость'),
        'created_at', r.created_at,
        'point_id', CASE WHEN r.target_type = 'point'::public.report_target_type THEN pt.id ELSE NULL END,
        'point_title', pt.title,
        'point_type', pt.point_type,
        'target_author_id', pt.author_id
      ) AS obj
    FROM public.reports r
    LEFT JOIN public.public_profiles rep ON rep.id = r.reporter_id
    LEFT JOIN public.points pt
      ON r.target_type = 'point'::public.report_target_type AND pt.id = r.target_id
    WHERE r.status = 'open'::public.report_status
    ORDER BY r.is_emergency_suspicious DESC, r.created_at DESC
    LIMIT 50
  ) sub;

  RETURN jsonb_build_object(
    'pending_caches', v_pending_caches,
    'open_reports', v_open_reports,
    'counts', jsonb_build_object(
      'pending_caches', jsonb_array_length(v_pending_caches),
      'open_reports', jsonb_array_length(v_open_reports)
    )
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_moderation_queue() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_moderation_queue() TO authenticated, service_role;

-- Resolve an open report cleanly (keeper/admin; ban_author is admin-only)
CREATE OR REPLACE FUNCTION public.resolve_report(
  p_report_id UUID,
  p_action TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_uid UUID := (SELECT auth.uid());
  v_is_admin BOOLEAN := FALSE;
  v_report RECORD;
  v_target_author UUID;
  v_target_trust public.trust_level;
  v_cache_approved BOOLEAN := FALSE;
  v_new_report_status public.report_status;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF NOT private.is_current_user_moderator() THEN
    RAISE EXCEPTION 'Forbidden: moderator privileges required' USING ERRCODE = '42501';
  END IF;

  IF p_report_id IS NULL OR p_action NOT IN ('dismiss', 'hide_target', 'ban_author') THEN
    RAISE EXCEPTION 'Invalid report resolution parameters' USING ERRCODE = '22023';
  END IF;

  v_is_admin := private.is_current_user_admin();
  IF p_action = 'ban_author' AND NOT v_is_admin THEN
    RAISE EXCEPTION 'Forbidden: only admin can ban users' USING ERRCODE = '42501';
  END IF;

  SELECT *
  INTO v_report
  FROM public.reports
  WHERE id = p_report_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Report not found' USING ERRCODE = 'P0002';
  END IF;

  v_new_report_status := CASE
    WHEN p_action = 'dismiss' THEN 'reviewed_dismissed'::public.report_status
    ELSE 'reviewed_valid'::public.report_status
  END;

  UPDATE public.reports
  SET status = v_new_report_status,
      resolved_by = v_uid,
      resolved_at = now()
  WHERE target_type = v_report.target_type
    AND target_id = v_report.target_id
    AND status = 'open'::public.report_status;

  IF v_report.target_type = 'point'::public.report_target_type THEN
    SELECT author_id INTO v_target_author
    FROM public.points
    WHERE id = v_report.target_id;

    IF p_action = 'dismiss' THEN
      UPDATE public.points
      SET is_quarantined = FALSE,
          updated_at = now()
      WHERE id = v_report.target_id;

      SELECT approved_by_moderator
      INTO v_cache_approved
      FROM public.tea_caches
      WHERE point_id = v_report.target_id;

      IF FOUND THEN
        UPDATE public.tea_caches
        SET cache_status = CASE
              WHEN v_cache_approved THEN 'active'::public.cache_status
              ELSE 'pending_moderation'::public.cache_status
            END,
            updated_at = now()
        WHERE point_id = v_report.target_id
          AND cache_status = 'emergency_hidden'::public.cache_status;
      END IF;
    ELSE
      UPDATE public.points
      SET is_quarantined = TRUE,
          updated_at = now()
      WHERE id = v_report.target_id;

      UPDATE public.tea_caches
      SET approved_by_moderator = FALSE,
          cache_status = 'rejected'::public.cache_status,
          updated_at = now()
      WHERE point_id = v_report.target_id;
    END IF;

  ELSIF v_report.target_type = 'comment'::public.report_target_type THEN
    SELECT author_id INTO v_target_author
    FROM public.comments
    WHERE id = v_report.target_id;

    UPDATE public.comments
    SET is_quarantined = (p_action <> 'dismiss'),
        updated_at = now()
    WHERE id = v_report.target_id;
  END IF;

  IF p_action = 'ban_author' AND v_target_author IS NOT NULL AND v_target_author <> v_uid THEN
    SELECT trust_level INTO v_target_trust
    FROM public.public_profiles
    WHERE id = v_target_author;

    IF v_target_trust IS DISTINCT FROM 'admin'::public.trust_level THEN
      INSERT INTO public.user_moderation_flags (user_id, is_banned, ban_reason, updated_by)
      VALUES (v_target_author, TRUE, 'Banned via report moderation', v_uid)
      ON CONFLICT (user_id) DO UPDATE
      SET is_banned = TRUE,
          ban_reason = 'Banned via report moderation',
          updated_by = v_uid,
          updated_at = now();
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'ok', TRUE,
    'report_id', p_report_id,
    'status', v_new_report_status
  );
END;
$$;

REVOKE ALL ON FUNCTION public.resolve_report(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.resolve_report(UUID, TEXT) TO authenticated, service_role;

-- ============================================================================
-- SECTION 4: Author's Own Caches Status Helper & Telegram Linking RPCs
-- ============================================================================

CREATE OR REPLACE FUNCTION public.get_my_caches()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_uid UUID := (SELECT auth.uid());
  v_rows JSONB;
BEGIN
  IF v_uid IS NULL THEN
    RETURN '[]'::jsonb;
  END IF;

  SELECT COALESCE(
    jsonb_agg(sub.obj ORDER BY sub.created_at DESC),
    '[]'::jsonb
  )
  INTO v_rows
  FROM (
    SELECT
      p.created_at,
      jsonb_build_object(
        'id', p.id,
        'point_type', p.point_type,
        'visibility', p.visibility,
        'editorial_status', p.editorial_status,
        'title', p.title,
        'description', p.description,
        'lat', ST_Y(tc.display_location::geometry),
        'lng', ST_X(tc.display_location::geometry),
        'cache_status', tc.cache_status,
        'cache_mode', tc.cache_mode,
        'cache_format', tc.cache_format,
        'cache_radius_meters', tc.radius_meters,
        'updated_at', p.updated_at
      ) AS obj
    FROM public.points p
    JOIN public.tea_caches tc ON tc.point_id = p.id
    WHERE p.author_id = v_uid
      AND p.point_type = 'cache'::public.point_type
      AND p.is_deleted = FALSE
    ORDER BY p.created_at DESC
    LIMIT 50
  ) sub;

  RETURN v_rows;
END;
$$;

REVOKE ALL ON FUNCTION public.get_my_caches() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_caches() TO authenticated, service_role;

-- One-time 15-minute cryptographic deep-link token to bind user's Telegram chat
-- to @bananada_bot for moderation cards & cache/spring notifications.
CREATE OR REPLACE FUNCTION public.create_telegram_link_token()
RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_uid UUID := (SELECT auth.uid());
  v_code TEXT;
  v_expires TIMESTAMPTZ := now() + interval '15 minutes';
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF private.is_current_user_banned() THEN
    RAISE EXCEPTION 'Account is banned' USING ERRCODE = '42501';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext('tg_link_token:' || v_uid::text));

  -- Expire any previous unconsumed linking tokens for this user
  UPDATE public.auth_challenges
  SET status = 'expired'::public.auth_challenge_status
  WHERE user_id = v_uid
    AND challenge_code LIKE 'lnk\_%' ESCAPE '\'
    AND status = 'pending'::public.auth_challenge_status;

  v_code := 'lnk_' || encode(gen_random_bytes(16), 'hex');

  INSERT INTO public.auth_challenges (
    challenge_code,
    user_id,
    status,
    expires_at
  )
  VALUES (
    v_code,
    v_uid,
    'pending'::public.auth_challenge_status,
    v_expires
  );

  RETURN jsonb_build_object(
    'ok', TRUE,
    'code', v_code,
    'deep_link', 'https://t.me/bananada_bot?start=' || v_code,
    'expires_at', v_expires
  );
END;
$$;

REVOKE ALL ON FUNCTION public.create_telegram_link_token() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_telegram_link_token() TO authenticated, service_role;

-- Safely unlink user's own Telegram notifications
CREATE OR REPLACE FUNCTION public.unlink_my_telegram()
RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_uid UUID := (SELECT auth.uid());
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  UPDATE public.private_accounts
  SET telegram_user_id = NULL,
      updated_at = now()
  WHERE id = v_uid;

  RETURN jsonb_build_object('ok', TRUE);
END;
$$;

REVOKE ALL ON FUNCTION public.unlink_my_telegram() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.unlink_my_telegram() TO authenticated, service_role;
