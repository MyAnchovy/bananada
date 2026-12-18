-- ============================================================================
-- Migration 10: Stage 5 Security Audit Hardening (P0/P1/P2 Fixes)
-- App: «Бананада» (от «Восьмой чаши»)
-- ============================================================================

SET search_path = public, extensions;

-- 1. Upper-bound length check in claim_telegram_notification (P2-5)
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
  v_clean TEXT := btrim(COALESCE(p_event_key, ''));
  v_rows INT := 0;
BEGIN
  IF char_length(v_clean) < 3 OR char_length(v_clean) > 200 THEN
    RETURN FALSE;
  END IF;

  INSERT INTO private.telegram_notification_events (event_key)
  VALUES (v_clean)
  ON CONFLICT (event_key) DO NOTHING;

  GET DIAGNOSTICS v_rows = ROW_COUNT;
  RETURN (v_rows > 0);
END;
$$;

REVOKE ALL ON FUNCTION public.claim_telegram_notification(TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_telegram_notification(TEXT) TO service_role;

-- 2. Exclude private points from moderation queue report joins (P2-2)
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
      AND p.visibility <> 'private'::public.point_visibility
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
      ON r.target_type = 'point'::public.report_target_type
      AND pt.id = r.target_id
      AND pt.visibility <> 'private'::public.point_visibility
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

-- 3. Harden resolve_report(): NULL guard, open-only guard, all target types,
--    private point boundary, fail-closed admin check (P1-3, P2-2, P2-5)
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

  IF p_report_id IS NULL
     OR p_action IS NULL
     OR p_action NOT IN ('dismiss', 'hide_target', 'ban_author') THEN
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

  IF v_report.status <> 'open'::public.report_status THEN
    RAISE EXCEPTION 'Report is already resolved' USING ERRCODE = '22023';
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
    WHERE id = v_report.target_id
      AND visibility <> 'private'::public.point_visibility;

    IF FOUND THEN
      IF p_action = 'dismiss' THEN
        UPDATE public.points
        SET is_quarantined = FALSE,
            updated_at = now()
        WHERE id = v_report.target_id
          AND visibility <> 'private'::public.point_visibility;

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
        WHERE id = v_report.target_id
          AND visibility <> 'private'::public.point_visibility;

        UPDATE public.tea_caches
        SET approved_by_moderator = FALSE,
            cache_status = 'rejected'::public.cache_status,
            updated_at = now()
        WHERE point_id = v_report.target_id;
      END IF;
    END IF;

  ELSIF v_report.target_type = 'comment'::public.report_target_type THEN
    SELECT author_id INTO v_target_author
    FROM public.comments
    WHERE id = v_report.target_id;

    UPDATE public.comments
    SET is_quarantined = (p_action <> 'dismiss'),
        updated_at = now()
    WHERE id = v_report.target_id;

  ELSIF v_report.target_type = 'photo'::public.report_target_type THEN
    SELECT author_id INTO v_target_author
    FROM public.point_photos
    WHERE id = v_report.target_id;

    UPDATE public.point_photos
    SET is_approved = (p_action = 'dismiss'),
        is_deleted = (p_action <> 'dismiss')
    WHERE id = v_report.target_id;

  ELSIF v_report.target_type = 'measurement'::public.report_target_type THEN
    SELECT author_id INTO v_target_author
    FROM public.spring_measurements
    WHERE id = v_report.target_id;

    IF p_action <> 'dismiss' THEN
      UPDATE public.spring_measurements
      SET is_deleted = TRUE
      WHERE id = v_report.target_id;
    END IF;

  ELSIF v_report.target_type = 'tea_review'::public.report_target_type THEN
    SELECT author_id INTO v_target_author
    FROM public.spring_tea_reviews
    WHERE id = v_report.target_id;

    IF p_action <> 'dismiss' THEN
      UPDATE public.spring_tea_reviews
      SET is_deleted = TRUE
      WHERE id = v_report.target_id;
    END IF;

  ELSIF v_report.target_type = 'checkin'::public.report_target_type THEN
    SELECT author_id INTO v_target_author
    FROM public.spot_checkins
    WHERE id = v_report.target_id;

    IF p_action <> 'dismiss' THEN
      UPDATE public.spot_checkins
      SET is_deleted = TRUE
      WHERE id = v_report.target_id;
    END IF;

  ELSIF v_report.target_type = 'cache_find'::public.report_target_type THEN
    SELECT finder_id INTO v_target_author
    FROM public.cache_finds
    WHERE id = v_report.target_id;

    IF p_action <> 'dismiss' THEN
      UPDATE public.cache_finds
      SET is_deleted = TRUE
      WHERE id = v_report.target_id;
    END IF;
  END IF;

  IF p_action = 'ban_author' AND v_target_author IS NOT NULL AND v_target_author <> v_uid THEN
    SELECT trust_level INTO v_target_trust
    FROM public.public_profiles
    WHERE id = v_target_author;

    IF FOUND AND v_target_trust <> 'admin'::public.trust_level THEN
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

-- 4. Rate-limit create_telegram_link_token() (max 10/hour) & expire pending tokens on unlink (P2-3)
CREATE OR REPLACE FUNCTION public.create_telegram_link_token()
RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_uid UUID := (SELECT auth.uid());
  v_recent_count BIGINT := 0;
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

  SELECT COUNT(*)
  INTO v_recent_count
  FROM public.auth_challenges
  WHERE user_id = v_uid
    AND challenge_code LIKE 'lnk\_%' ESCAPE '\'
    AND created_at >= now() - interval '1 hour';

  IF v_recent_count >= 10 THEN
    RAISE EXCEPTION 'Too many Telegram link requests; try again later'
      USING ERRCODE = 'P0001';
  END IF;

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

  UPDATE public.auth_challenges
  SET status = 'expired'::public.auth_challenge_status
  WHERE user_id = v_uid
    AND challenge_code LIKE 'lnk\_%' ESCAPE '\'
    AND status = 'pending'::public.auth_challenge_status;

  RETURN jsonb_build_object('ok', TRUE);
END;
$$;

REVOKE ALL ON FUNCTION public.unlink_my_telegram() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.unlink_my_telegram() TO authenticated, service_role;

-- 5. Atomic service_role-only Telegram link token consumption RPC (eliminates TOCTOU, checks ban) (P1-4)
CREATE OR REPLACE FUNCTION public.consume_telegram_link_token(
  p_code TEXT,
  p_telegram_user_id BIGINT
)
RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_challenge RECORD;
  v_existing_owner UUID;
  v_is_banned BOOLEAN := FALSE;
  v_profile RECORD;
BEGIN
  IF p_code IS NULL OR p_code !~ '^lnk_[a-f0-9]{32}$' OR p_telegram_user_id IS NULL OR p_telegram_user_id <= 0 THEN
    RETURN jsonb_build_object('ok', FALSE, 'status', 'invalid_or_expired');
  END IF;

  SELECT id, user_id, status, expires_at
  INTO v_challenge
  FROM public.auth_challenges
  WHERE challenge_code = p_code
  FOR UPDATE;

  IF NOT FOUND
     OR v_challenge.user_id IS NULL
     OR v_challenge.status <> 'pending'::public.auth_challenge_status
     OR v_challenge.expires_at <= now() THEN
    RETURN jsonb_build_object('ok', FALSE, 'status', 'invalid_or_expired');
  END IF;

  SELECT COALESCE(is_banned, FALSE)
  INTO v_is_banned
  FROM public.user_moderation_flags
  WHERE user_id = v_challenge.user_id;

  IF COALESCE(v_is_banned, FALSE) THEN
    UPDATE public.auth_challenges
    SET status = 'expired'::public.auth_challenge_status
    WHERE id = v_challenge.id;
    RETURN jsonb_build_object('ok', FALSE, 'status', 'banned');
  END IF;

  SELECT id
  INTO v_existing_owner
  FROM public.private_accounts
  WHERE telegram_user_id = p_telegram_user_id
  FOR UPDATE;

  IF FOUND AND v_existing_owner <> v_challenge.user_id THEN
    RETURN jsonb_build_object('ok', FALSE, 'status', 'already_bound');
  END IF;

  UPDATE public.private_accounts
  SET telegram_user_id = p_telegram_user_id,
      updated_at = now()
  WHERE id = v_challenge.user_id;

  UPDATE public.auth_challenges
  SET status = 'consumed'::public.auth_challenge_status,
      telegram_user_id = p_telegram_user_id,
      consumed_at = now()
  WHERE id = v_challenge.id;

  SELECT display_name, trust_level
  INTO v_profile
  FROM public.public_profiles
  WHERE id = v_challenge.user_id;

  RETURN jsonb_build_object(
    'ok', TRUE,
    'status', 'linked',
    'user_id', v_challenge.user_id,
    'display_name', COALESCE(v_profile.display_name, 'Чайный путник'),
    'trust_level', COALESCE(v_profile.trust_level::TEXT, 'newcomer')
  );
END;
$$;

REVOKE ALL ON FUNCTION public.consume_telegram_link_token(TEXT, BIGINT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.consume_telegram_link_token(TEXT, BIGINT) TO service_role;
