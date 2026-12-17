-- ============================================================================
-- Migration 05: Self-Moderation, Anti-Sybil Confirmations, Weighted Reports,
--               Media Pipeline Quotas, Telegram Auth Challenges & Rate Limits
-- App: «Бананада» (от «Восьмой чаши»)
-- ============================================================================

SET search_path = public, extensions;

-- 1. Point Confirmations (Anti-Sybil Trust Promotion)
CREATE TABLE public.point_confirmations (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  point_id UUID NOT NULL REFERENCES public.points(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.public_profiles(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),

  CONSTRAINT point_confirmations_unique_pair UNIQUE (point_id, user_id)
);

-- Non-partial FK index on user_id (point_id is already leading column in UNIQUE constraint)
CREATE INDEX point_confirmations_user_created_idx
  ON public.point_confirmations (user_id, created_at DESC);

CREATE OR REPLACE FUNCTION private.guard_point_confirmations_insert()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_point RECORD;
  v_is_banned BOOLEAN := FALSE;
BEGIN
  SELECT COALESCE(is_banned, FALSE)
  INTO v_is_banned
  FROM public.user_moderation_flags
  WHERE user_id = NEW.user_id;

  IF COALESCE(v_is_banned, FALSE) THEN
    RAISE EXCEPTION 'Account is banned' USING ERRCODE = '42501';
  END IF;

  SELECT id, author_id, point_type, visibility, is_deleted, is_quarantined
  INTO v_point
  FROM public.points
  WHERE id = NEW.point_id;

  IF NOT FOUND
     OR v_point.visibility <> 'public'::public.point_visibility
     OR v_point.is_deleted = TRUE
     OR v_point.is_quarantined = TRUE THEN
    RAISE EXCEPTION 'Only active public points can be confirmed' USING ERRCODE = '23514';
  END IF;

  IF v_point.author_id IS NOT NULL AND v_point.author_id = NEW.user_id THEN
    RAISE EXCEPTION 'Cannot confirm your own point' USING ERRCODE = '23514';
  END IF;

  IF v_point.point_type = 'cache'::public.point_type THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.tea_caches
      WHERE point_id = NEW.point_id
        AND approved_by_moderator = TRUE
        AND cache_status IN (
          'active'::public.cache_status,
          'stale'::public.cache_status,
          'needs_check'::public.cache_status
        )
    ) THEN
      RAISE EXCEPTION 'Cannot confirm an unapproved or inactive tea cache' USING ERRCODE = '23514';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_point_confirmations_insert() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_point_confirmations_guard_insert
  BEFORE INSERT ON public.point_confirmations
  FOR EACH ROW
  EXECUTE FUNCTION private.guard_point_confirmations_insert();

-- Anti-Sybil Trigger:
--   - Counts ONLY confirmations from non-shadowbanned, non-banned trusted / keeper / admin users.
--   - Newcomers CANNOT boost other newcomers to trusted!
--   - Automatically promotes newcomer -> trusted once verified_contributions >= 2.
CREATE OR REPLACE FUNCTION private.handle_point_confirmation()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_point_id UUID;
  v_author_id UUID;
  v_point_conf_count INT := 0;
  v_author_verified INT := 0;
  v_author_trust public.trust_level;
  v_author_hidden BOOLEAN := FALSE;
BEGIN
  v_point_id := CASE WHEN TG_OP = 'DELETE' THEN OLD.point_id ELSE NEW.point_id END;

  SELECT author_id INTO v_author_id
  FROM public.points
  WHERE id = v_point_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  -- Recompute valid trusted+ confirmations for this point
  SELECT COUNT(*)::INT
  INTO v_point_conf_count
  FROM public.point_confirmations pc
  JOIN public.public_profiles pp ON pp.id = pc.user_id
  LEFT JOIN public.user_moderation_flags umf ON umf.user_id = pc.user_id
  WHERE pc.point_id = v_point_id
    AND pp.trust_level >= 'trusted'::public.trust_level
    AND COALESCE(umf.is_shadowbanned, FALSE) = FALSE
    AND COALESCE(umf.is_banned, FALSE) = FALSE;

  UPDATE public.points
  SET confirmations_count = v_point_conf_count,
      updated_at = now()
  WHERE id = v_point_id;

  -- Recompute author's verified_contributions and check newcomer -> trusted promotion
  IF v_author_id IS NOT NULL THEN
    SELECT COUNT(*)::INT
    INTO v_author_verified
    FROM public.point_confirmations pc
    JOIN public.points p ON p.id = pc.point_id
    JOIN public.public_profiles confirmer ON confirmer.id = pc.user_id
    LEFT JOIN public.user_moderation_flags conf_umf ON conf_umf.user_id = pc.user_id
    WHERE p.author_id = v_author_id
      AND p.visibility = 'public'::public.point_visibility
      AND p.is_deleted = FALSE
      AND p.is_quarantined = FALSE
      AND pc.user_id <> v_author_id
      AND confirmer.trust_level >= 'trusted'::public.trust_level
      AND COALESCE(conf_umf.is_shadowbanned, FALSE) = FALSE
      AND COALESCE(conf_umf.is_banned, FALSE) = FALSE;

    SELECT trust_level INTO v_author_trust
    FROM public.public_profiles
    WHERE id = v_author_id
    FOR UPDATE;

    SELECT COALESCE(is_shadowbanned, FALSE) OR COALESCE(is_banned, FALSE)
    INTO v_author_hidden
    FROM public.user_moderation_flags
    WHERE user_id = v_author_id;

    UPDATE public.public_profiles
    SET verified_contributions = v_author_verified,
        trust_level = CASE
          WHEN v_author_trust = 'newcomer'::public.trust_level
               AND v_author_verified >= 2
               AND COALESCE(v_author_hidden, FALSE) = FALSE
            THEN 'trusted'::public.trust_level
          ELSE trust_level
        END,
        updated_at = now()
    WHERE id = v_author_id;
  END IF;

  RETURN NULL;
END;
$$;

REVOKE ALL ON FUNCTION private.handle_point_confirmation() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_point_confirmations_sync
  AFTER INSERT OR DELETE ON public.point_confirmations
  FOR EACH ROW
  EXECUTE FUNCTION private.handle_point_confirmation();

-- 2. Weighted Reports & Auto-Quarantine Table
CREATE TABLE public.reports (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  target_type public.report_target_type NOT NULL,
  target_id UUID NOT NULL,
  reporter_id UUID REFERENCES public.public_profiles(id) ON DELETE SET NULL,
  reporter_fingerprint TEXT
    CONSTRAINT reports_fingerprint_len CHECK (reporter_fingerprint IS NULL OR char_length(reporter_fingerprint) <= 128),
  reason TEXT NOT NULL
    CONSTRAINT reports_reason_len CHECK (char_length(btrim(reason)) BETWEEN 2 AND 100),
  details TEXT
    CONSTRAINT reports_details_len CHECK (details IS NULL OR char_length(details) <= 1000),
  is_emergency_suspicious BOOLEAN NOT NULL DEFAULT FALSE,
  weight NUMERIC(4,2) NOT NULL DEFAULT 0.00
    CONSTRAINT reports_weight_range CHECK (weight >= 0.00 AND weight <= 10.00),
  status public.report_status NOT NULL DEFAULT 'open',
  resolved_by UUID REFERENCES public.public_profiles(id) ON DELETE SET NULL,
  resolved_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),

  CONSTRAINT reports_reporter_required_unless_emergency CHECK (
    reporter_id IS NOT NULL OR is_emergency_suspicious = TRUE
  )
);

-- Separate uniqueness key for regular vs emergency open reports so a regular report
-- NEVER causes 23505 unique_violation when pressing the emergency safety button!
CREATE UNIQUE INDEX reports_unique_open_user_target_idx
  ON public.reports (target_type, target_id, reporter_id, is_emergency_suspicious)
  WHERE reporter_id IS NOT NULL AND status = 'open';

CREATE INDEX reports_target_status_idx
  ON public.reports (target_type, target_id, status);

CREATE INDEX reports_reporter_id_idx
  ON public.reports (reporter_id, created_at DESC)
  WHERE reporter_id IS NOT NULL;

CREATE INDEX reports_resolved_by_idx
  ON public.reports (resolved_by)
  WHERE resolved_by IS NOT NULL;

CREATE INDEX reports_open_queue_idx
  ON public.reports (is_emergency_suspicious DESC, created_at DESC)
  WHERE status = 'open';

CREATE INDEX reports_fingerprint_emergency_idx
  ON public.reports (reporter_fingerprint, created_at DESC)
  WHERE is_emergency_suspicious = TRUE AND reporter_fingerprint IS NOT NULL;

-- Partial index for the unified anon + newcomer global emergency circuit breaker (weight = 0.00)
CREATE INDEX reports_anon_emergency_created_idx
  ON public.reports (created_at DESC)
  WHERE is_emergency_suspicious = TRUE AND weight = 0.00;

-- Internal weight lookup for privileged callers (e.g. report_suspicious_cache RPC)
CREATE OR REPLACE FUNCTION private.compute_weight_for_user(p_user_id UUID)
RETURNS NUMERIC(4,2)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_trust public.trust_level;
  v_hidden BOOLEAN := FALSE;
BEGIN
  IF p_user_id IS NULL THEN
    RETURN 0.00;
  END IF;

  SELECT COALESCE(is_shadowbanned, FALSE) OR COALESCE(is_banned, FALSE)
  INTO v_hidden
  FROM public.user_moderation_flags
  WHERE user_id = p_user_id;

  IF COALESCE(v_hidden, FALSE) THEN
    RETURN 0.00;
  END IF;

  SELECT trust_level INTO v_trust
  FROM public.public_profiles
  WHERE id = p_user_id;

  RETURN CASE v_trust
    WHEN 'admin'::public.trust_level   THEN 10.00
    WHEN 'keeper'::public.trust_level  THEN 3.00
    WHEN 'trusted'::public.trust_level THEN 1.00
    ELSE 0.00
  END;
END;
$$;

REVOKE ALL ON FUNCTION private.compute_weight_for_user(UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.compute_weight_for_user(UUID) TO service_role;

-- Narrow SECURITY DEFINER helper for authenticated callers: strictly scoped to auth.uid()
CREATE OR REPLACE FUNCTION private.current_user_report_weight()
RETURNS NUMERIC(4,2)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
  SELECT private.compute_weight_for_user((SELECT auth.uid()));
$$;

REVOKE ALL ON FUNCTION private.current_user_report_weight() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.current_user_report_weight() TO authenticated, service_role;

-- Narrow SECURITY DEFINER helper: validates target existence/visibility & enforces report rate-limits
-- (Upgraded in Migration 07 via CREATE OR REPLACE to also enforce club_only visibility!)
CREATE OR REPLACE FUNCTION private.validate_and_lock_report_submission(
  p_target_type public.report_target_type,
  p_target_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_uid UUID := (SELECT auth.uid());
  v_trust public.trust_level;
  v_recent_count BIGINT := 0;
  v_target_ok BOOLEAN := FALSE;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF private.is_current_user_banned() THEN
    RAISE EXCEPTION 'Account is banned' USING ERRCODE = '42501';
  END IF;

  -- Verify target actually exists and is not deleted / private
  IF p_target_type = 'point'::public.report_target_type THEN
    SELECT EXISTS (
      SELECT 1 FROM public.points p
      WHERE p.id = p_target_id
        AND p.is_deleted = FALSE
        AND p.visibility <> 'private'::public.point_visibility
    ) INTO v_target_ok;
  ELSIF p_target_type = 'comment'::public.report_target_type THEN
    SELECT EXISTS (
      SELECT 1 FROM public.comments c
      JOIN public.points p ON p.id = c.point_id
      WHERE c.id = p_target_id AND c.is_deleted = FALSE
        AND p.is_deleted = FALSE AND p.visibility <> 'private'::public.point_visibility
    ) INTO v_target_ok;
  ELSIF p_target_type = 'photo'::public.report_target_type THEN
    SELECT EXISTS (
      SELECT 1 FROM public.point_photos ph
      JOIN public.points p ON p.id = ph.point_id
      WHERE ph.id = p_target_id AND ph.is_deleted = FALSE
        AND p.is_deleted = FALSE AND p.visibility <> 'private'::public.point_visibility
    ) INTO v_target_ok;
  ELSIF p_target_type = 'measurement'::public.report_target_type THEN
    SELECT EXISTS (
      SELECT 1 FROM public.spring_measurements sm
      JOIN public.points p ON p.id = sm.point_id
      WHERE sm.id = p_target_id AND sm.is_deleted = FALSE
        AND p.is_deleted = FALSE AND p.visibility <> 'private'::public.point_visibility
    ) INTO v_target_ok;
  ELSIF p_target_type = 'tea_review'::public.report_target_type THEN
    SELECT EXISTS (
      SELECT 1 FROM public.spring_tea_reviews r
      JOIN public.points p ON p.id = r.point_id
      WHERE r.id = p_target_id AND r.is_deleted = FALSE
        AND p.is_deleted = FALSE AND p.visibility <> 'private'::public.point_visibility
    ) INTO v_target_ok;
  ELSIF p_target_type = 'checkin'::public.report_target_type THEN
    SELECT EXISTS (
      SELECT 1 FROM public.spot_checkins sc
      JOIN public.points p ON p.id = sc.point_id
      WHERE sc.id = p_target_id AND sc.is_deleted = FALSE
        AND p.is_deleted = FALSE AND p.visibility <> 'private'::public.point_visibility
    ) INTO v_target_ok;
  ELSIF p_target_type = 'cache_find'::public.report_target_type THEN
    SELECT EXISTS (
      SELECT 1 FROM public.cache_finds cf
      JOIN public.points p ON p.id = cf.cache_id
      WHERE cf.id = p_target_id AND cf.is_deleted = FALSE
        AND p.is_deleted = FALSE AND p.visibility <> 'private'::public.point_visibility
    ) INTO v_target_ok;
  END IF;

  IF NOT v_target_ok THEN
    RAISE EXCEPTION 'Report target not found or not accessible' USING ERRCODE = '23514';
  END IF;

  -- Per-user report rate limits (newcomer <= 5/24h, trusted <= 20/24h)
  v_trust := private.current_user_trust_level();
  IF v_trust NOT IN ('keeper'::public.trust_level, 'admin'::public.trust_level) THEN
    PERFORM pg_advisory_xact_lock(hashtext('report_limit:' || v_uid::text));

    SELECT COUNT(*)
    INTO v_recent_count
    FROM public.reports
    WHERE reporter_id = v_uid
      AND created_at >= now() - interval '24 hours';

    IF v_trust = 'newcomer'::public.trust_level AND v_recent_count >= 5 THEN
      RAISE EXCEPTION 'Daily limit reached: newcomers can submit at most 5 reports per 24 hours'
        USING ERRCODE = 'P0001';
    ELSIF v_trust = 'trusted'::public.trust_level AND v_recent_count >= 20 THEN
      RAISE EXCEPTION 'Daily limit reached: trusted members can submit at most 20 reports per 24 hours'
        USING ERRCODE = 'P0001';
    END IF;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION private.validate_and_lock_report_submission(public.report_target_type, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.validate_and_lock_report_submission(public.report_target_type, UUID) TO authenticated, service_role;

-- SECURITY INVOKER guard & server-side weight calculation on reports
CREATE OR REPLACE FUNCTION private.prepare_report_write()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, extensions
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    NEW.status := 'open'::public.report_status;
    NEW.resolved_by := NULL;
    NEW.resolved_at := NULL;

    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin') THEN
      -- Non-privileged callers MUST use report_suspicious_cache() RPC for emergency alerts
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

CREATE TRIGGER trg_reports_prepare_write
  BEFORE INSERT OR UPDATE ON public.reports
  FOR EACH ROW
  EXECUTE FUNCTION private.prepare_report_write();

-- Weighted Auto-Quarantine & Emergency Cache Hide Trigger:
--   - Emergency suspicious report on a cache -> immediate hide!
--   - Total weight >= 3.0 from trusted+ -> auto-quarantine + marks open reports 'auto_actioned'
--   - IMMUNITY: verified_by_8cha and is_partner points are NEVER auto-quarantined!
CREATE OR REPLACE FUNCTION private.apply_report_auto_quarantine()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_total_weight NUMERIC(10,2);
  v_point RECORD;
  v_reporter_hidden BOOLEAN := FALSE;
  v_quarantined BOOLEAN := FALSE;
BEGIN
  IF NEW.reporter_id IS NOT NULL THEN
    SELECT COALESCE(is_shadowbanned, FALSE) OR COALESCE(is_banned, FALSE)
    INTO v_reporter_hidden
    FROM public.user_moderation_flags
    WHERE user_id = NEW.reporter_id;
  END IF;

  -- Case 1: Immediate physical-safety hide for suspicious tea cache
  IF NEW.is_emergency_suspicious = TRUE
     AND NEW.target_type = 'point'::public.report_target_type
     AND COALESCE(v_reporter_hidden, FALSE) = FALSE THEN
    IF EXISTS (SELECT 1 FROM public.tea_caches WHERE point_id = NEW.target_id) THEN
      UPDATE public.tea_caches
      SET cache_status = 'emergency_hidden',
          updated_at = now()
      WHERE point_id = NEW.target_id
        AND cache_status <> 'emergency_hidden';

      UPDATE public.points
      SET is_quarantined = TRUE,
          updated_at = now()
      WHERE id = NEW.target_id
        AND point_type = 'cache'::public.point_type
        AND is_quarantined = FALSE;
    END IF;
    RETURN NULL;
  END IF;

  -- Case 2: Weighted auto-quarantine (requires trusted+ weight > 0)
  IF NEW.weight <= 0 THEN
    RETURN NULL;
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtext('report_quarantine:' || NEW.target_type::text || ':' || NEW.target_id::text)
  );

  SELECT COALESCE(SUM(weight), 0.00)
  INTO v_total_weight
  FROM public.reports
  WHERE target_type = NEW.target_type
    AND target_id = NEW.target_id
    AND status = 'open'::public.report_status
    AND is_emergency_suspicious = FALSE
    AND weight > 0;

  IF v_total_weight < 3.00 THEN
    RETURN NULL;
  END IF;

  IF NEW.target_type = 'point'::public.report_target_type THEN
    SELECT id, editorial_status, is_partner, is_quarantined
    INTO v_point
    FROM public.points
    WHERE id = NEW.target_id
    FOR UPDATE;

    -- Immunity rule: verified_by_8cha and partner venues cannot be brigaded off the map
    IF FOUND
       AND v_point.editorial_status <> 'verified_by_8cha'::public.editorial_status
       AND v_point.is_partner = FALSE
       AND v_point.is_quarantined = FALSE THEN
      UPDATE public.points
      SET is_quarantined = TRUE,
          updated_at = now()
      WHERE id = NEW.target_id;
      v_quarantined := TRUE;
    END IF;

  ELSIF NEW.target_type = 'comment'::public.report_target_type THEN
    UPDATE public.comments
    SET is_quarantined = TRUE,
        updated_at = now()
    WHERE id = NEW.target_id
      AND is_quarantined = FALSE;
    IF FOUND THEN
      v_quarantined := TRUE;
    END IF;

  ELSIF NEW.target_type = 'photo'::public.report_target_type THEN
    UPDATE public.point_photos
    SET is_approved = FALSE
    WHERE id = NEW.target_id
      AND is_approved = TRUE;
    IF FOUND THEN
      v_quarantined := TRUE;
    END IF;
  END IF;

  -- Transition contributing open reports to auto_actioned once auto-quarantine fires
  IF v_quarantined THEN
    UPDATE public.reports
    SET status = 'auto_actioned'::public.report_status,
        resolved_at = now()
    WHERE target_type = NEW.target_type
      AND target_id = NEW.target_id
      AND status = 'open'::public.report_status
      AND is_emergency_suspicious = FALSE;
  END IF;

  RETURN NULL;
END;
$$;

REVOKE ALL ON FUNCTION private.apply_report_auto_quarantine() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_reports_auto_quarantine
  AFTER INSERT ON public.reports
  FOR EACH ROW
  EXECUTE FUNCTION private.apply_report_auto_quarantine();

-- 3. Media Uploads Tracking (Daily Quotas, EXIF-Pipeline Binding & Orphan File Cleanup)
CREATE TABLE public.media_uploads (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.public_profiles(id) ON DELETE CASCADE,
  bucket TEXT NOT NULL
    CONSTRAINT media_uploads_bucket_len CHECK (char_length(btrim(bucket)) BETWEEN 1 AND 64),
  object_path TEXT NOT NULL UNIQUE
    CONSTRAINT media_uploads_path_len CHECK (char_length(btrim(object_path)) BETWEEN 1 AND 500),
  status public.media_upload_status NOT NULL DEFAULT 'pending',
  size_bytes BIGINT NOT NULL
    CONSTRAINT media_uploads_size_range CHECK (size_bytes > 0 AND size_bytes <= 20971520),
  mime_type TEXT
    CONSTRAINT media_uploads_mime_allowed CHECK (
      mime_type IS NULL OR mime_type IN ('image/webp', 'image/jpeg', 'image/png', 'image/heic', 'image/heif')
    ),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Non-partial FK index + fast daily quota lookup
CREATE INDEX media_uploads_user_created_idx
  ON public.media_uploads (user_id, created_at DESC);

-- Fast orphan cleanup sweep for unattached uploads
CREATE INDEX media_uploads_pending_cleanup_idx
  ON public.media_uploads (created_at ASC)
  WHERE status = 'pending';

CREATE TRIGGER trg_media_uploads_updated_at
  BEFORE UPDATE ON public.media_uploads
  FOR EACH ROW
  EXECUTE FUNCTION private.set_updated_at();

-- Clients can only read their own upload records; server Edge Function manages mutations
REVOKE ALL ON TABLE public.media_uploads FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.media_uploads TO authenticated;
GRANT ALL ON TABLE public.media_uploads TO service_role;

-- Bind point_photos INSERT strictly to server-verified media_uploads (prevents raw EXIF/SVG bypass!)
CREATE OR REPLACE FUNCTION private.verify_current_user_pending_media(p_full_path TEXT)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.media_uploads mu
    WHERE mu.user_id = (SELECT auth.uid())
      AND mu.object_path = p_full_path
      AND mu.status = 'pending'::public.media_upload_status
  );
$$;

REVOKE ALL ON FUNCTION private.verify_current_user_pending_media(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.verify_current_user_pending_media(TEXT) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION private.guard_point_photos_media_pipeline()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, extensions
AS $$
BEGIN
  IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin')
     AND NOT private.is_current_user_moderator() THEN
    IF NEW.thumb_path ~* '^(https?:|data:|javascript:)'
       OR position('..' IN NEW.thumb_path) > 0
       OR position('..' IN NEW.full_path) > 0 THEN
      RAISE EXCEPTION 'Invalid media storage path' USING ERRCODE = '22023';
    END IF;

    IF NOT private.verify_current_user_pending_media(NEW.full_path) THEN
      RAISE EXCEPTION 'Photo must be uploaded through the server media pipeline before attaching'
        USING ERRCODE = '42501';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_point_photos_media_pipeline() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_point_photos_require_media_upload
  BEFORE INSERT ON public.point_photos
  FOR EACH ROW
  EXECUTE FUNCTION private.guard_point_photos_media_pipeline();

CREATE OR REPLACE FUNCTION private.attach_point_photo_media()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
BEGIN
  UPDATE public.media_uploads
  SET status = 'attached'::public.media_upload_status,
      updated_at = now()
  WHERE user_id = NEW.author_id
    AND object_path IN (NEW.full_path, NEW.thumb_path)
    AND status = 'pending'::public.media_upload_status;

  RETURN NULL;
END;
$$;

REVOKE ALL ON FUNCTION private.attach_point_photo_media() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_point_photos_attach_media_upload
  AFTER INSERT ON public.point_photos
  FOR EACH ROW
  EXECUTE FUNCTION private.attach_point_photo_media();

-- 4. Telegram Bot Auth Challenges (COMPLETELY CLOSED to anon & authenticated)
CREATE TABLE public.auth_challenges (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  challenge_code TEXT NOT NULL UNIQUE
    CONSTRAINT auth_challenges_code_len CHECK (char_length(challenge_code) BETWEEN 6 AND 128),
  backup_code_hash TEXT
    CONSTRAINT auth_challenges_backup_hash_len CHECK (backup_code_hash IS NULL OR char_length(backup_code_hash) <= 128),
  telegram_user_id BIGINT
    CONSTRAINT auth_challenges_tg_id_pos CHECK (telegram_user_id IS NULL OR telegram_user_id > 0),
  user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE,
  status public.auth_challenge_status NOT NULL DEFAULT 'pending',
  expires_at TIMESTAMPTZ NOT NULL,
  consumed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),

  CONSTRAINT auth_challenges_expires_after_created CHECK (expires_at > created_at)
);

CREATE INDEX auth_challenges_user_id_idx
  ON public.auth_challenges (user_id)
  WHERE user_id IS NOT NULL;

CREATE INDEX auth_challenges_telegram_user_idx
  ON public.auth_challenges (telegram_user_id, created_at DESC)
  WHERE telegram_user_id IS NOT NULL;

CREATE INDEX auth_challenges_active_expires_idx
  ON public.auth_challenges (expires_at)
  WHERE status IN ('pending', 'verified');

-- Hard lockdown: accessed exclusively by Telegram auth Edge Function via service_role
REVOKE ALL ON TABLE public.auth_challenges FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE public.auth_challenges TO service_role;

-- 5. Narrow SECURITY DEFINER Rate-Limit Helpers (strictly scoped to caller auth.uid())
CREATE OR REPLACE FUNCTION private.check_and_lock_newcomer_point_limit()
RETURNS VOID
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_uid UUID := (SELECT auth.uid());
  v_recent_count BIGINT := 0;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext('rate_limit_points:' || v_uid::text));

  -- Count ALL non-private points (public, club_only, friends_only) published/promoted in last 24h
  SELECT COUNT(*)
  INTO v_recent_count
  FROM public.points
  WHERE author_id = v_uid
    AND visibility <> 'private'::public.point_visibility
    AND (
      created_at >= now() - interval '24 hours'
      OR updated_at >= now() - interval '24 hours'
    );

  IF v_recent_count >= 2 THEN
    RAISE EXCEPTION 'Daily limit reached: newcomers can publish at most 2 public points per 24 hours'
      USING ERRCODE = 'P0001';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION private.check_and_lock_newcomer_point_limit() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.check_and_lock_newcomer_point_limit() TO authenticated, service_role;

CREATE OR REPLACE FUNCTION private.check_and_lock_newcomer_comment_limit()
RETURNS VOID
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_uid UUID := (SELECT auth.uid());
  v_recent_count BIGINT := 0;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext('rate_limit_comments:' || v_uid::text));

  SELECT COUNT(*)
  INTO v_recent_count
  FROM public.comments
  WHERE author_id = v_uid
    AND created_at >= now() - interval '24 hours';

  IF v_recent_count >= 5 THEN
    RAISE EXCEPTION 'Daily limit reached: newcomers can post at most 5 comments per 24 hours'
      USING ERRCODE = 'P0001';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION private.check_and_lock_newcomer_comment_limit() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.check_and_lock_newcomer_comment_limit() TO authenticated, service_role;

-- 6. Server-Side Rate-Limit & Newcomer Restriction Trigger (`enforce_newcomer_limits`)
-- SECURITY INVOKER so `current_user` reliably reflects the actual calling role!
-- Enforces:
--   - Hard block for banned users
--   - Newcomers: max 2 non-private points / 24h (incl. private -> non-private promotion),
--                max 5 comments / 24h
--   - Newcomers: CANNOT create tea caches
--   - Newcomers: NO links, shorteners, @handles or obfuscated URLs in comments or non-private points
--   - Only admin/service_role can create 'teahouse' points
CREATE OR REPLACE FUNCTION private.enforce_newcomer_limits()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, extensions
AS $$
DECLARE
  v_trust public.trust_level;
BEGIN
  -- Privileged backend jobs / migrations / SECURITY DEFINER RPCs / service_role bypass
  IF current_user IN ('postgres', 'service_role', 'supabase_admin') THEN
    RETURN NEW;
  END IF;

  IF private.is_current_user_banned() THEN
    RAISE EXCEPTION 'Account is banned' USING ERRCODE = '42501';
  END IF;

  v_trust := private.current_user_trust_level();
  IF v_trust IS NULL THEN
    RAISE EXCEPTION 'User profile not found' USING ERRCODE = '42501';
  END IF;

  IF TG_TABLE_NAME = 'points' THEN
    IF TG_OP = 'INSERT' AND NEW.author_id IS NULL THEN
      RAISE EXCEPTION 'author_id is required' USING ERRCODE = '42501';
    END IF;

    IF NEW.point_type = 'teahouse'::public.point_type
       AND v_trust <> 'admin'::public.trust_level THEN
      RAISE EXCEPTION 'Only administrators can create or modify teahouse points' USING ERRCODE = '42501';
    END IF;

    IF NEW.point_type = 'cache'::public.point_type
       AND v_trust = 'newcomer'::public.trust_level THEN
      RAISE EXCEPTION 'Newcomers cannot create tea caches; trusted status required' USING ERRCODE = '42501';
    END IF;

    -- Covers ALL non-private visibilities (public, club_only, friends_only)
    IF v_trust = 'newcomer'::public.trust_level
       AND NEW.visibility <> 'private'::public.point_visibility THEN
      IF private.contains_link_or_obfuscation(NEW.title)
         OR private.contains_link_or_obfuscation(NEW.description) THEN
        RAISE EXCEPTION 'Newcomers cannot include links or handles in public points' USING ERRCODE = '42501';
      END IF;

      -- Enforce 2 non-private points / 24h limit on INSERT and on private -> non-private promotion
      IF TG_OP = 'INSERT'
         OR (TG_OP = 'UPDATE' AND OLD.visibility = 'private'::public.point_visibility) THEN
        PERFORM private.check_and_lock_newcomer_point_limit();
      END IF;
    END IF;

  ELSIF TG_TABLE_NAME = 'comments' THEN
    IF v_trust = 'newcomer'::public.trust_level THEN
      -- Check links/obfuscation on BOTH INSERT and UPDATE OF body
      IF private.contains_link_or_obfuscation(NEW.body) THEN
        RAISE EXCEPTION 'Newcomers cannot post links, handles, or obfuscated URLs in comments'
          USING ERRCODE = '42501';
      END IF;

      IF TG_OP = 'INSERT' THEN
        PERFORM private.check_and_lock_newcomer_comment_limit();
      END IF;
    END IF;

  ELSIF TG_TABLE_NAME = 'tea_caches' THEN
    IF v_trust = 'newcomer'::public.trust_level THEN
      RAISE EXCEPTION 'Newcomers cannot create tea caches; trusted status required' USING ERRCODE = '42501';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.enforce_newcomer_limits() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_points_enforce_newcomer_limits
  BEFORE INSERT OR UPDATE OF visibility, title, description ON public.points
  FOR EACH ROW
  EXECUTE FUNCTION private.enforce_newcomer_limits();

CREATE TRIGGER trg_comments_enforce_newcomer_limits
  BEFORE INSERT OR UPDATE OF body ON public.comments
  FOR EACH ROW
  EXECUTE FUNCTION private.enforce_newcomer_limits();

CREATE TRIGGER trg_tea_caches_enforce_newcomer_limits
  BEFORE INSERT ON public.tea_caches
  FOR EACH ROW
  EXECUTE FUNCTION private.enforce_newcomer_limits();
