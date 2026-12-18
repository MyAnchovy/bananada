-- ============================================================================
-- Migration 08: Re-Audit P2 Hardening, Atomic Media Consumption & Quota RPC,
--               Storage Buckets (No Listing Policy), Hardened Photo Binding,
--               Updated Map Viewport RPC, Point Detail RPC & Atomic Create RPC
-- App: «Бананада» (от «Восьмой чаши») — Stage 4
-- ============================================================================

SET search_path = public, extensions;

-- ============================================================================
-- SECTION 1: Safe Storage Path Validator & Atomic Media Consumption (P1-1, P1-2)
-- Replaces check-then-attach (TOCTOU) with single atomic BEFORE INSERT consumption.
-- ============================================================================

CREATE OR REPLACE FUNCTION private.is_safe_storage_object_path(p_path TEXT)
RETURNS BOOLEAN
LANGUAGE sql
IMMUTABLE
SECURITY INVOKER
SET search_path = public, extensions, pg_temp
AS $$
  SELECT
    p_path IS NOT NULL
    AND char_length(p_path) BETWEEN 3 AND 500
    AND p_path !~* '^(https?:|data:|javascript:)'
    AND left(p_path, 1) <> '/'
    AND position('..' IN p_path) = 0
    AND position('//' IN p_path) = 0
    AND position('\' IN p_path) = 0
    AND p_path !~ '[[:space:][:cntrl:]]'
    AND p_path ~ '^[A-Za-z0-9._-]+/[A-Za-z0-9._/-]+$';
$$;

REVOKE ALL ON FUNCTION private.is_safe_storage_object_path(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_safe_storage_object_path(TEXT) TO authenticated, service_role;

-- Atomically transitions caller's pending media_uploads row(s) -> 'attached' in BEFORE INSERT.
-- Locks candidate rows FOR UPDATE first so a partial mismatch never mutates any row,
-- completely eliminating concurrent TOCTOU and multi-row INSERT reuse!
CREATE OR REPLACE FUNCTION private.consume_current_user_pending_media(
  p_bucket TEXT,
  p_full_path TEXT,
  p_thumb_path TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_uid UUID := (SELECT auth.uid());
  v_paths TEXT[];
  v_expected INT;
  v_found INT := 0;
  v_updated INT := 0;
BEGIN
  IF v_uid IS NULL OR p_bucket IS NULL OR p_full_path IS NULL THEN
    RETURN FALSE;
  END IF;

  IF p_bucket NOT IN ('point-photos', 'cache-secrets-media') THEN
    RETURN FALSE;
  END IF;

  IF NOT private.is_safe_storage_object_path(p_full_path) THEN
    RETURN FALSE;
  END IF;

  IF p_thumb_path IS NOT NULL AND NOT private.is_safe_storage_object_path(p_thumb_path) THEN
    RETURN FALSE;
  END IF;

  IF p_thumb_path IS NULL OR p_thumb_path = p_full_path THEN
    v_paths := ARRAY[p_full_path];
    v_expected := 1;
  ELSE
    v_paths := ARRAY[p_full_path, p_thumb_path];
    v_expected := 2;
  END IF;

  -- Lock matching pending rows first so mismatched pairs never partially consume
  SELECT COUNT(*)::INT
  INTO v_found
  FROM (
    SELECT mu.id
    FROM public.media_uploads mu
    WHERE mu.user_id = v_uid
      AND mu.bucket = p_bucket
      AND mu.object_path = ANY(v_paths)
      AND mu.status = 'pending'::public.media_upload_status
    FOR UPDATE
  ) locked;

  IF v_found <> v_expected THEN
    RETURN FALSE;
  END IF;

  UPDATE public.media_uploads
  SET status = 'attached'::public.media_upload_status,
      updated_at = now()
  WHERE user_id = v_uid
    AND bucket = p_bucket
    AND object_path = ANY(v_paths)
    AND status = 'pending'::public.media_upload_status;

  GET DIAGNOSTICS v_updated = ROW_COUNT;
  RETURN (v_updated = v_expected);
END;
$$;

REVOKE ALL ON FUNCTION private.consume_current_user_pending_media(TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.consume_current_user_pending_media(TEXT, TEXT, TEXT) TO authenticated, service_role;

-- Update point_photos pipeline guard to atomically consume in BEFORE INSERT
CREATE OR REPLACE FUNCTION private.guard_point_photos_media_pipeline()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, extensions
AS $$
BEGIN
  IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin') THEN
    IF NOT private.is_safe_storage_object_path(NEW.full_path)
       OR NOT private.is_safe_storage_object_path(NEW.thumb_path) THEN
      RAISE EXCEPTION 'Invalid media storage path' USING ERRCODE = '22023';
    END IF;

    IF NOT private.is_current_user_moderator() THEN
      IF NOT private.consume_current_user_pending_media('point-photos', NEW.full_path, NEW.thumb_path) THEN
        RAISE EXCEPTION 'Photo full_path and thumb_path must be uploaded via upload-photo pipeline'
          USING ERRCODE = '42501';
      END IF;
    ELSE
      -- Best-effort mark moderator-uploaded media as attached so orphan cleanup preserves it
      PERFORM private.consume_current_user_pending_media('point-photos', NEW.full_path, NEW.thumb_path);
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_point_photos_media_pipeline() FROM PUBLIC, anon, authenticated;

-- Drop obsolete AFTER INSERT attach trigger & non-atomic verify helper (replaced above)
DROP TRIGGER IF EXISTS trg_point_photos_attach_media_upload ON public.point_photos;
DROP FUNCTION IF EXISTS private.attach_point_photo_media();
DROP FUNCTION IF EXISTS private.verify_current_user_pending_media(TEXT);

-- ============================================================================
-- SECTION 2: Re-Audit P2 & P1-2 / P2-3 Trigger Hardening
-- ============================================================================

-- 2.1 Lock emergency_hidden tea caches against ANY non-moderator edits
CREATE OR REPLACE FUNCTION private.guard_tea_caches_write()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, extensions
AS $$
DECLARE
  v_lng DOUBLE PRECISION;
  v_lat DOUBLE PRECISION;
  v_is_mod BOOLEAN := FALSE;
BEGIN
  v_lng := ST_X(NEW.display_location::geometry);
  v_lat := ST_Y(NEW.display_location::geometry);

  -- NaN-safe coordinate validation
  IF v_lng IS NULL OR v_lat IS NULL
     OR NOT (v_lng BETWEEN -180.0 AND 180.0)
     OR NOT (v_lat BETWEEN -90.0 AND 90.0)
     OR (v_lng = 0.0 AND v_lat = 0.0) THEN
    RAISE EXCEPTION 'Invalid display_location coordinates' USING ERRCODE = '22023';
  END IF;

  IF TG_OP = 'INSERT' THEN
    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin') THEN
      RAISE EXCEPTION 'Tea caches must be created via create_tea_cache() RPC' USING ERRCODE = '42501';
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM public.points
      WHERE id = NEW.point_id AND point_type = 'cache'::public.point_type
    ) THEN
      RAISE EXCEPTION 'tea_caches.point_id must reference a point of type cache' USING ERRCODE = '23514';
    END IF;

  ELSIF TG_OP = 'UPDATE' THEN
    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin') THEN
      IF private.is_current_user_banned() THEN
        RAISE EXCEPTION 'Account is banned' USING ERRCODE = '42501';
      END IF;

      -- Immutable location, format, radius, and surprise mode
      IF NEW.point_id IS DISTINCT FROM OLD.point_id
         OR NEW.display_location IS DISTINCT FROM OLD.display_location
         OR NEW.cache_format IS DISTINCT FROM OLD.cache_format
         OR NEW.radius_meters IS DISTINCT FROM OLD.radius_meters
         OR NEW.is_surprise IS DISTINCT FROM OLD.is_surprise THEN
        RAISE EXCEPTION 'Cannot modify immutable tea cache location, format, radius, or surprise flag'
          USING ERRCODE = '42501';
      END IF;

      v_is_mod := private.is_current_user_moderator();

      IF NOT v_is_mod THEN
        -- Emergency-hidden caches are completely frozen until moderator review
        IF OLD.cache_status = 'emergency_hidden'::public.cache_status THEN
          RAISE EXCEPTION 'Emergency-hidden tea caches cannot be edited by non-moderators'
            USING ERRCODE = '42501';
        END IF;

        IF NEW.approved_by_moderator IS DISTINCT FROM OLD.approved_by_moderator
           OR NEW.approved_by IS DISTINCT FROM OLD.approved_by
           OR NEW.approved_at IS DISTINCT FROM OLD.approved_at
           OR NEW.last_verified_at IS DISTINCT FROM OLD.last_verified_at
           OR NEW.not_found_count IS DISTINCT FROM OLD.not_found_count THEN
          RAISE EXCEPTION 'Only moderators can change cache moderation or verification fields'
            USING ERRCODE = '42501';
        END IF;

        -- Authors may only archive their own cache; cannot self-activate or clear flags
        IF NEW.cache_status IS DISTINCT FROM OLD.cache_status
           AND NEW.cache_status <> 'archived'::public.cache_status THEN
          RAISE EXCEPTION 'Authors can only archive a tea cache; status changes require moderation'
            USING ERRCODE = '42501';
        END IF;

        -- Bait-and-switch protection: editing text/venue/mode of an approved cache forces re-moderation
        IF OLD.approved_by_moderator = TRUE
           AND NEW.cache_status <> 'archived'::public.cache_status
           AND (
             NEW.public_content_desc IS DISTINCT FROM OLD.public_content_desc
             OR NEW.hint_text IS DISTINCT FROM OLD.hint_text
             OR NEW.shelf_venue_name IS DISTINCT FROM OLD.shelf_venue_name
             OR NEW.shelf_venue_address IS DISTINCT FROM OLD.shelf_venue_address
             OR NEW.shelf_hours IS DISTINCT FROM OLD.shelf_hours
             OR NEW.cache_mode IS DISTINCT FROM OLD.cache_mode
           ) THEN
          NEW.approved_by_moderator := FALSE;
          NEW.approved_by := NULL;
          NEW.approved_at := NULL;
          NEW.cache_status := 'pending_moderation'::public.cache_status;
        END IF;
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_tea_caches_write() FROM PUBLIC, anon, authenticated;

-- 2.2 Photos added to a tea cache by non-moderators ALWAYS require moderator approval
CREATE OR REPLACE FUNCTION private.guard_point_photos_write()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, extensions
AS $$
DECLARE
  v_point RECORD;
  v_is_mod BOOLEAN := FALSE;
BEGIN
  IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin') THEN
    IF private.is_current_user_banned() THEN
      RAISE EXCEPTION 'Account is banned' USING ERRCODE = '42501';
    END IF;

    v_is_mod := private.is_current_user_moderator();

    IF TG_OP = 'INSERT' THEN
      SELECT point_type, author_id
      INTO v_point
      FROM public.points
      WHERE id = NEW.point_id
        AND is_deleted = FALSE;

      IF NOT FOUND THEN
        RAISE EXCEPTION 'Target point not found or deleted' USING ERRCODE = '23514';
      END IF;

      -- Only point author or moderator may attach photos to tea caches and teahouses
      IF v_point.point_type IN ('cache'::public.point_type, 'teahouse'::public.point_type)
         AND NOT v_is_mod
         AND v_point.author_id IS DISTINCT FROM (SELECT auth.uid()) THEN
        RAISE EXCEPTION 'Only the author or a moderator can add photos to a tea cache or teahouse'
          USING ERRCODE = '42501';
      END IF;

      -- Cache photos submitted by non-moderators require explicit moderator approval
      IF v_point.point_type = 'cache'::public.point_type AND NOT v_is_mod THEN
        NEW.is_approved := FALSE;
      ELSE
        NEW.is_approved := TRUE;
      END IF;

      NEW.is_deleted := FALSE;

    ELSIF TG_OP = 'UPDATE' THEN
      IF NEW.id IS DISTINCT FROM OLD.id
         OR NEW.point_id IS DISTINCT FROM OLD.point_id
         OR NEW.author_id IS DISTINCT FROM OLD.author_id
         OR NEW.thumb_path IS DISTINCT FROM OLD.thumb_path
         OR NEW.full_path IS DISTINCT FROM OLD.full_path
         OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
        RAISE EXCEPTION 'Cannot modify immutable photo fields' USING ERRCODE = '42501';
      END IF;

      IF NEW.is_approved IS DISTINCT FROM OLD.is_approved AND NOT v_is_mod THEN
        RAISE EXCEPTION 'Only moderators can change photo approval status' USING ERRCODE = '42501';
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_point_photos_write() FROM PUBLIC, anon, authenticated;

-- 2.3 P2-3: Newcomer link check on spring_details.alert_note
CREATE OR REPLACE FUNCTION private.guard_spring_details_write()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, extensions
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.points
      WHERE id = NEW.point_id AND point_type = 'spring'::public.point_type
    ) THEN
      RAISE EXCEPTION 'spring_details.point_id must reference a point of type spring' USING ERRCODE = '23514';
    END IF;
  END IF;

  -- Server-maintained aggregate cache columns cannot be forged directly by clients
  IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin') THEN
    IF NOT private.is_current_user_moderator()
       AND private.current_user_trust_level() = 'newcomer'::public.trust_level
       AND private.contains_link_or_obfuscation(NEW.alert_note) THEN
      RAISE EXCEPTION 'Newcomers cannot include links or handles in spring alert notes'
        USING ERRCODE = '42501';
    END IF;

    IF TG_OP = 'INSERT' THEN
      NEW.latest_ppm := NULL;
      NEW.latest_ph := NULL;
      NEW.latest_measured_at := NULL;
      NEW.best_teas_summary := '{}'::jsonb;
    ELSIF TG_OP = 'UPDATE' THEN
      IF NEW.point_id IS DISTINCT FROM OLD.point_id
         OR NEW.latest_ppm IS DISTINCT FROM OLD.latest_ppm
         OR NEW.latest_ph IS DISTINCT FROM OLD.latest_ph
         OR NEW.latest_measured_at IS DISTINCT FROM OLD.latest_measured_at
         OR NEW.best_teas_summary IS DISTINCT FROM OLD.best_teas_summary THEN
        RAISE EXCEPTION 'Cannot modify server-cached spring metrics directly' USING ERRCODE = '42501';
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_spring_details_write() FROM PUBLIC, anon, authenticated;

-- 2.4 P2-3: Newcomer link check on spring_measurements.taste_tags (+ notes)
CREATE OR REPLACE FUNCTION private.guard_spring_measurements_write()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, extensions
AS $$
DECLARE
  v_is_mod BOOLEAN := FALSE;
  v_tags_text TEXT;
BEGIN
  v_tags_text := array_to_string(COALESCE(NEW.taste_tags, '{}'::text[]), ' ');

  IF TG_OP = 'INSERT' THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.points
      WHERE id = NEW.point_id AND point_type = 'spring'::public.point_type AND is_deleted = FALSE
    ) THEN
      RAISE EXCEPTION 'spring_measurements.point_id must reference an active spring' USING ERRCODE = '23514';
    END IF;

    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin') THEN
      IF private.is_current_user_banned() THEN
        RAISE EXCEPTION 'Account is banned' USING ERRCODE = '42501';
      END IF;

      IF private.current_user_trust_level() = 'newcomer'::public.trust_level
         AND (
           private.contains_link_or_obfuscation(NEW.notes)
           OR private.contains_link_or_obfuscation(v_tags_text)
         ) THEN
        RAISE EXCEPTION 'Newcomers cannot include links or handles in measurement notes or taste tags'
          USING ERRCODE = '42501';
      END IF;

      NEW.is_deleted := FALSE;
      NEW.is_outlier := CASE
        WHEN NEW.ppm IS NOT NULL THEN private.is_newcomer_ppm_outlier(NEW.point_id, NEW.ppm)
        ELSE FALSE
      END;
    END IF;

  ELSIF TG_OP = 'UPDATE' THEN
    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin') THEN
      IF private.is_current_user_banned() THEN
        RAISE EXCEPTION 'Account is banned' USING ERRCODE = '42501';
      END IF;

      IF NEW.id IS DISTINCT FROM OLD.id
         OR NEW.point_id IS DISTINCT FROM OLD.point_id
         OR NEW.author_id IS DISTINCT FROM OLD.author_id
         OR NEW.client_uuid IS DISTINCT FROM OLD.client_uuid
         OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
        RAISE EXCEPTION 'Cannot modify immutable measurement fields' USING ERRCODE = '42501';
      END IF;

      v_is_mod := private.is_current_user_moderator();

      IF NOT v_is_mod THEN
        -- ppm and ph are immutable after creation (prevents post-INSERT outlier bypass)
        IF NEW.ppm IS DISTINCT FROM OLD.ppm OR NEW.ph IS DISTINCT FROM OLD.ph THEN
          RAISE EXCEPTION 'Cannot modify ppm or ph after creation; submit a new measurement instead'
            USING ERRCODE = '42501';
        END IF;

        IF NEW.is_outlier IS DISTINCT FROM OLD.is_outlier THEN
          RAISE EXCEPTION 'Only moderators can change measurement outlier flag' USING ERRCODE = '42501';
        END IF;

        IF private.current_user_trust_level() = 'newcomer'::public.trust_level
           AND (
             private.contains_link_or_obfuscation(NEW.notes)
             OR private.contains_link_or_obfuscation(v_tags_text)
           ) THEN
          RAISE EXCEPTION 'Newcomers cannot include links or handles in measurement notes or taste tags'
            USING ERRCODE = '42501';
        END IF;
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_spring_measurements_write() FROM PUBLIC, anon, authenticated;

-- 2.5 P1-2: Bind spot_checkins photos to media_uploads + forbid non-mod photo UPDATE
CREATE OR REPLACE FUNCTION private.guard_spot_checkins_write()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, extensions
AS $$
DECLARE
  v_is_mod BOOLEAN := FALSE;
BEGIN
  NEW.photo_full_path := NULLIF(btrim(COALESCE(NEW.photo_full_path, '')), '');
  NEW.photo_thumb_path := NULLIF(btrim(COALESCE(NEW.photo_thumb_path, '')), '');

  IF TG_OP = 'INSERT' THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.points
      WHERE id = NEW.point_id
        AND point_type IN ('spot'::public.point_type, 'teahouse'::public.point_type)
        AND is_deleted = FALSE
    ) THEN
      RAISE EXCEPTION 'spot_checkins.point_id must reference an active spot or teahouse' USING ERRCODE = '23514';
    END IF;

    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin') THEN
      IF private.is_current_user_banned() THEN
        RAISE EXCEPTION 'Account is banned' USING ERRCODE = '42501';
      END IF;

      v_is_mod := private.is_current_user_moderator();

      IF NEW.photo_full_path IS NOT NULL OR NEW.photo_thumb_path IS NOT NULL THEN
        IF NEW.photo_full_path IS NULL OR NEW.photo_thumb_path IS NULL
           OR NOT private.is_safe_storage_object_path(NEW.photo_full_path)
           OR NOT private.is_safe_storage_object_path(NEW.photo_thumb_path) THEN
          RAISE EXCEPTION 'Both photo_full_path and photo_thumb_path must be valid storage paths'
            USING ERRCODE = '22023';
        END IF;

        IF NOT v_is_mod THEN
          IF NOT private.consume_current_user_pending_media('point-photos', NEW.photo_full_path, NEW.photo_thumb_path) THEN
            RAISE EXCEPTION 'Check-in photo must be uploaded via upload-photo pipeline'
              USING ERRCODE = '42501';
          END IF;
        ELSE
          PERFORM private.consume_current_user_pending_media('point-photos', NEW.photo_full_path, NEW.photo_thumb_path);
        END IF;
      END IF;

      IF private.current_user_trust_level() = 'newcomer'::public.trust_level
         AND (
           private.contains_link_or_obfuscation(NEW.tea_name)
           OR private.contains_link_or_obfuscation(NEW.notes)
         ) THEN
        RAISE EXCEPTION 'Newcomers cannot include links or handles in check-ins'
          USING ERRCODE = '42501';
      END IF;

      -- Allow recent offline Outbox dates (up to 30 days back), never future dates
      IF NEW.checked_date IS NULL
         OR NEW.checked_date > CURRENT_DATE
         OR NEW.checked_date < (CURRENT_DATE - 30) THEN
        NEW.checked_date := CURRENT_DATE;
      END IF;
      NEW.is_deleted := FALSE;
    END IF;

  ELSIF TG_OP = 'UPDATE' THEN
    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin') THEN
      IF private.is_current_user_banned() THEN
        RAISE EXCEPTION 'Account is banned' USING ERRCODE = '42501';
      END IF;

      IF NEW.id IS DISTINCT FROM OLD.id
         OR NEW.point_id IS DISTINCT FROM OLD.point_id
         OR NEW.author_id IS DISTINCT FROM OLD.author_id
         OR NEW.checked_date IS DISTINCT FROM OLD.checked_date
         OR NEW.client_uuid IS DISTINCT FROM OLD.client_uuid
         OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
        RAISE EXCEPTION 'Cannot modify immutable check-in fields' USING ERRCODE = '42501';
      END IF;

      v_is_mod := private.is_current_user_moderator();

      IF NOT v_is_mod THEN
        IF NEW.photo_full_path IS DISTINCT FROM OLD.photo_full_path
           OR NEW.photo_thumb_path IS DISTINCT FROM OLD.photo_thumb_path THEN
          RAISE EXCEPTION 'Cannot modify check-in photo paths after creation' USING ERRCODE = '42501';
        END IF;

        IF private.current_user_trust_level() = 'newcomer'::public.trust_level
           AND (
             private.contains_link_or_obfuscation(NEW.tea_name)
             OR private.contains_link_or_obfuscation(NEW.notes)
           ) THEN
          RAISE EXCEPTION 'Newcomers cannot include links or handles in check-ins'
            USING ERRCODE = '42501';
        END IF;
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_spot_checkins_write() FROM PUBLIC, anon, authenticated;

-- Defense-in-depth column-level GRANT UPDATE on spot_checkins (drop photo path updates from clients)
REVOKE UPDATE ON TABLE public.spot_checkins FROM authenticated;
GRANT UPDATE (
  tea_name,
  notes,
  is_deleted
) ON TABLE public.spot_checkins TO authenticated;

-- 2.6 P1-2: Bind create_spot_checkin() RPC photos to media_uploads as well
CREATE OR REPLACE FUNCTION public.create_spot_checkin(
  p_point_id UUID,
  p_tea_name TEXT DEFAULT NULL,
  p_notes TEXT DEFAULT NULL,
  p_photo_thumb_path TEXT DEFAULT NULL,
  p_photo_full_path TEXT DEFAULT NULL,
  p_client_uuid UUID DEFAULT NULL,
  p_checked_date DATE DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_caller UUID := (SELECT auth.uid());
  v_checked_date DATE;
  v_full_path TEXT;
  v_thumb_path TEXT;
  v_row RECORD;
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF private.is_current_user_banned() THEN
    RAISE EXCEPTION 'Account is banned' USING ERRCODE = '42501';
  END IF;

  IF p_point_id IS NULL THEN
    RAISE EXCEPTION 'p_point_id is required' USING ERRCODE = '22023';
  END IF;

  -- Idempotent Outbox replay (scoped strictly to caller)
  IF p_client_uuid IS NOT NULL THEN
    SELECT id, point_id, author_id, tea_name, notes, photo_thumb_path, photo_full_path, checked_date
    INTO v_row
    FROM public.spot_checkins
    WHERE client_uuid = p_client_uuid
      AND author_id = v_caller;

    IF FOUND THEN
      RETURN jsonb_build_object(
        'id', v_row.id,
        'point_id', v_row.point_id,
        'author_id', v_row.author_id,
        'tea_name', v_row.tea_name,
        'notes', v_row.notes,
        'photo_thumb_path', v_row.photo_thumb_path,
        'photo_full_path', v_row.photo_full_path,
        'checked_date', v_row.checked_date,
        'idempotent_replay', TRUE
      );
    END IF;
  END IF;

  IF NOT private.is_point_visible_to_caller(p_point_id) THEN
    RAISE EXCEPTION 'Point not found or not accessible' USING ERRCODE = '23514';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.points
    WHERE id = p_point_id
      AND point_type IN ('spot'::public.point_type, 'teahouse'::public.point_type)
      AND is_deleted = FALSE
  ) THEN
    RAISE EXCEPTION 'Check-ins are only allowed on active spots or teahouses' USING ERRCODE = '23514';
  END IF;

  IF private.current_user_trust_level() = 'newcomer'::public.trust_level
     AND (
       private.contains_link_or_obfuscation(p_tea_name)
       OR private.contains_link_or_obfuscation(p_notes)
     ) THEN
    RAISE EXCEPTION 'Newcomers cannot include links or handles in check-ins' USING ERRCODE = '42501';
  END IF;

  v_full_path := NULLIF(btrim(COALESCE(p_photo_full_path, '')), '');
  v_thumb_path := NULLIF(btrim(COALESCE(p_photo_thumb_path, '')), '');

  IF v_full_path IS NOT NULL OR v_thumb_path IS NOT NULL THEN
    IF v_full_path IS NULL OR v_thumb_path IS NULL
       OR NOT private.is_safe_storage_object_path(v_full_path)
       OR NOT private.is_safe_storage_object_path(v_thumb_path) THEN
      RAISE EXCEPTION 'Both photo_full_path and photo_thumb_path must be valid storage paths'
        USING ERRCODE = '22023';
    END IF;

    IF NOT private.is_current_user_moderator() THEN
      IF NOT private.consume_current_user_pending_media('point-photos', v_full_path, v_thumb_path) THEN
        RAISE EXCEPTION 'Check-in photo must be uploaded via upload-photo pipeline'
          USING ERRCODE = '42501';
      END IF;
    ELSE
      PERFORM private.consume_current_user_pending_media('point-photos', v_full_path, v_thumb_path);
    END IF;
  END IF;

  IF p_checked_date IS NULL
     OR p_checked_date > CURRENT_DATE
     OR p_checked_date < (CURRENT_DATE - 30) THEN
    v_checked_date := CURRENT_DATE;
  ELSE
    v_checked_date := p_checked_date;
  END IF;

  INSERT INTO public.spot_checkins (
    point_id,
    author_id,
    tea_name,
    notes,
    photo_thumb_path,
    photo_full_path,
    checked_date,
    client_uuid
  )
  VALUES (
    p_point_id,
    v_caller,
    NULLIF(btrim(COALESCE(p_tea_name, '')), ''),
    NULLIF(btrim(COALESCE(p_notes, '')), ''),
    v_thumb_path,
    v_full_path,
    v_checked_date,
    p_client_uuid
  )
  RETURNING id, point_id, author_id, tea_name, notes, photo_thumb_path, photo_full_path, checked_date
  INTO v_row;

  -- Strictly returns public fields only (NEVER created_at!)
  RETURN jsonb_build_object(
    'id', v_row.id,
    'point_id', v_row.point_id,
    'author_id', v_row.author_id,
    'tea_name', v_row.tea_name,
    'notes', v_row.notes,
    'photo_thumb_path', v_row.photo_thumb_path,
    'photo_full_path', v_row.photo_full_path,
    'checked_date', v_row.checked_date
  );
END;
$$;

REVOKE ALL ON FUNCTION public.create_spot_checkin(UUID, TEXT, TEXT, TEXT, TEXT, UUID, DATE) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_spot_checkin(UUID, TEXT, TEXT, TEXT, TEXT, UUID, DATE) TO authenticated, service_role;

-- 2.7 P1-2: Bind cache_finds photos to media_uploads + forbid non-mod photo UPDATE
CREATE OR REPLACE FUNCTION private.guard_cache_finds_write()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, extensions
AS $$
DECLARE
  v_is_mod BOOLEAN := FALSE;
BEGIN
  NEW.photo_full_path := NULLIF(btrim(COALESCE(NEW.photo_full_path, '')), '');
  NEW.photo_thumb_path := NULLIF(btrim(COALESCE(NEW.photo_thumb_path, '')), '');

  IF TG_OP = 'INSERT' THEN
    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin') THEN
      PERFORM private.check_and_lock_cache_find_limits(NEW.cache_id);

      v_is_mod := private.is_current_user_moderator();

      IF NEW.photo_full_path IS NOT NULL OR NEW.photo_thumb_path IS NOT NULL THEN
        IF NEW.photo_full_path IS NULL OR NEW.photo_thumb_path IS NULL
           OR NOT private.is_safe_storage_object_path(NEW.photo_full_path)
           OR NOT private.is_safe_storage_object_path(NEW.photo_thumb_path) THEN
          RAISE EXCEPTION 'Both photo_full_path and photo_thumb_path must be valid storage paths'
            USING ERRCODE = '22023';
        END IF;

        IF NOT v_is_mod THEN
          IF NOT private.consume_current_user_pending_media('point-photos', NEW.photo_full_path, NEW.photo_thumb_path) THEN
            RAISE EXCEPTION 'Cache find photo must be uploaded via upload-photo pipeline'
              USING ERRCODE = '42501';
          END IF;
        ELSE
          PERFORM private.consume_current_user_pending_media('point-photos', NEW.photo_full_path, NEW.photo_thumb_path);
        END IF;
      END IF;

      IF private.current_user_trust_level() = 'newcomer'::public.trust_level
         AND private.contains_link_or_obfuscation(NEW.note) THEN
        RAISE EXCEPTION 'Newcomers cannot include links or handles in cache find notes'
          USING ERRCODE = '42501';
      END IF;

      NEW.is_deleted := FALSE;
    ELSE
      IF NOT EXISTS (
        SELECT 1
        FROM public.tea_caches tc
        JOIN public.points p ON p.id = tc.point_id
        WHERE tc.point_id = NEW.cache_id
          AND tc.approved_by_moderator = TRUE
          AND tc.cache_status IN (
            'active'::public.cache_status,
            'stale'::public.cache_status,
            'needs_check'::public.cache_status
          )
          AND p.is_deleted = FALSE
          AND p.is_quarantined = FALSE
      ) THEN
        RAISE EXCEPTION 'Cannot log a find on an inactive, unapproved, or hidden tea cache'
          USING ERRCODE = '23514';
      END IF;
    END IF;

  ELSIF TG_OP = 'UPDATE' THEN
    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin') THEN
      IF private.is_current_user_banned() THEN
        RAISE EXCEPTION 'Account is banned' USING ERRCODE = '42501';
      END IF;

      IF NEW.id IS DISTINCT FROM OLD.id
         OR NEW.cache_id IS DISTINCT FROM OLD.cache_id
         OR NEW.finder_id IS DISTINCT FROM OLD.finder_id
         OR NEW.action_type IS DISTINCT FROM OLD.action_type
         OR NEW.client_uuid IS DISTINCT FROM OLD.client_uuid
         OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
        RAISE EXCEPTION 'Cannot modify immutable cache_find fields' USING ERRCODE = '42501';
      END IF;

      v_is_mod := private.is_current_user_moderator();

      IF NOT v_is_mod THEN
        IF NEW.photo_full_path IS DISTINCT FROM OLD.photo_full_path
           OR NEW.photo_thumb_path IS DISTINCT FROM OLD.photo_thumb_path THEN
          RAISE EXCEPTION 'Cannot modify cache find photo paths after creation' USING ERRCODE = '42501';
        END IF;

        IF private.current_user_trust_level() = 'newcomer'::public.trust_level
           AND private.contains_link_or_obfuscation(NEW.note) THEN
          RAISE EXCEPTION 'Newcomers cannot include links or handles in cache find notes'
            USING ERRCODE = '42501';
        END IF;
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_cache_finds_write() FROM PUBLIC, anon, authenticated;

-- Defense-in-depth column-level GRANT UPDATE on cache_finds (drop photo path updates from clients)
REVOKE UPDATE ON TABLE public.cache_finds FROM authenticated;
GRANT UPDATE (
  note,
  is_deleted
) ON TABLE public.cache_finds TO authenticated;

-- 2.8 P1-2: Bind create_tea_cache() moderator_content_photo_path to cache-secrets-media
CREATE OR REPLACE FUNCTION public.create_tea_cache(
  p_title TEXT,
  p_exact_lng DOUBLE PRECISION,
  p_exact_lat DOUBLE PRECISION,
  p_cache_mode public.cache_mode,
  p_cache_format public.cache_format,
  p_radius_meters INT DEFAULT 0,
  p_visibility public.point_visibility DEFAULT 'public',
  p_description TEXT DEFAULT NULL,
  p_is_surprise BOOLEAN DEFAULT FALSE,
  p_public_content_desc TEXT DEFAULT NULL,
  p_hint_text TEXT DEFAULT NULL,
  p_moderator_content_photo_path TEXT DEFAULT NULL,
  p_shelf_venue_name TEXT DEFAULT NULL,
  p_shelf_venue_address TEXT DEFAULT NULL,
  p_shelf_hours TEXT DEFAULT NULL,
  p_client_uuid UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_caller UUID := (SELECT auth.uid());
  v_exact_geog geography(Point, 4326);
  v_display_geog geography(Point, 4326);
  v_clean_mod_photo_path TEXT;
  v_point_id UUID;
  v_existing RECORD;
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF NOT private.is_current_user_trusted_or_above() THEN
    RAISE EXCEPTION 'Only trusted members can create tea caches' USING ERRCODE = '42501';
  END IF;

  -- Idempotent Outbox retry check (scoped strictly to caller)
  IF p_client_uuid IS NOT NULL THEN
    SELECT p.id, tc.display_location, tc.radius_meters, tc.cache_status
    INTO v_existing
    FROM public.points p
    JOIN public.tea_caches tc ON tc.point_id = p.id
    WHERE p.client_uuid = p_client_uuid
      AND p.author_id = v_caller;

    IF FOUND THEN
      RETURN jsonb_build_object(
        'ok', TRUE,
        'point_id', v_existing.id,
        'display_lng', ST_X(v_existing.display_location::geometry),
        'display_lat', ST_Y(v_existing.display_location::geometry),
        'radius_meters', v_existing.radius_meters,
        'cache_status', v_existing.cache_status,
        'idempotent_replay', TRUE
      );
    END IF;
  END IF;

  -- NaN-safe coordinate validation
  IF p_exact_lng IS NULL OR p_exact_lat IS NULL
     OR NOT (p_exact_lng BETWEEN -180.0 AND 180.0)
     OR NOT (p_exact_lat BETWEEN -90.0 AND 90.0)
     OR (p_exact_lng = 0.0 AND p_exact_lat = 0.0) THEN
    RAISE EXCEPTION 'Invalid coordinates' USING ERRCODE = '22023';
  END IF;

  IF p_visibility = 'club_only'::public.point_visibility THEN
    IF NOT private.has_club_access() THEN
      RAISE EXCEPTION 'Club access required to create club_only tea caches' USING ERRCODE = '42501';
    END IF;
  ELSIF p_visibility <> 'public'::public.point_visibility THEN
    RAISE EXCEPTION 'Tea caches must have public or club_only visibility' USING ERRCODE = '22023';
  END IF;

  IF p_cache_format IN ('radius_photo'::public.cache_format, 'radius_riddle'::public.cache_format) THEN
    IF p_radius_meters IS NULL OR p_radius_meters < 50 OR p_radius_meters > 500 THEN
      RAISE EXCEPTION 'Radius caches require radius_meters between 50 and 500' USING ERRCODE = '22023';
    END IF;
  ELSE
    IF COALESCE(p_radius_meters, 0) <> 0 THEN
      RAISE EXCEPTION 'Exact and tea_shelf caches must have radius_meters = 0' USING ERRCODE = '22023';
    END IF;
  END IF;

  v_clean_mod_photo_path := NULLIF(btrim(COALESCE(p_moderator_content_photo_path, '')), '');

  IF COALESCE(p_is_surprise, FALSE) = TRUE AND v_clean_mod_photo_path IS NULL THEN
    RAISE EXCEPTION 'Surprise caches require a moderator content photo for pre-moderation'
      USING ERRCODE = '22023';
  END IF;

  -- Atomically validate & consume caller's pending upload in private cache-secrets-media bucket
  IF v_clean_mod_photo_path IS NOT NULL THEN
    IF NOT private.is_safe_storage_object_path(v_clean_mod_photo_path) THEN
      RAISE EXCEPTION 'Invalid moderator content photo path' USING ERRCODE = '22023';
    END IF;

    IF NOT private.consume_current_user_pending_media('cache-secrets-media', v_clean_mod_photo_path, NULL) THEN
      RAISE EXCEPTION 'Moderator content photo must be uploaded via upload-photo pipeline (purpose=cache_secret)'
        USING ERRCODE = '42501';
    END IF;
  END IF;

  v_exact_geog := ST_SetSRID(ST_MakePoint(p_exact_lng, p_exact_lat), 4326)::geography;

  IF p_cache_format IN ('radius_photo'::public.cache_format, 'radius_riddle'::public.cache_format) THEN
    v_display_geog := private.generate_jittered_location(v_exact_geog, p_radius_meters);
  ELSE
    v_display_geog := v_exact_geog;
  END IF;

  -- Store ONLY display_location in public.points so exact coordinates NEVER leak to map queries
  INSERT INTO public.points (
    author_id,
    point_type,
    visibility,
    title,
    description,
    location,
    client_uuid
  )
  VALUES (
    v_caller,
    'cache'::public.point_type,
    p_visibility,
    p_title,
    p_description,
    v_display_geog,
    p_client_uuid
  )
  RETURNING id INTO v_point_id;

  INSERT INTO public.tea_caches (
    point_id,
    display_location,
    radius_meters,
    cache_mode,
    cache_format,
    cache_status,
    is_surprise,
    public_content_desc,
    hint_text,
    shelf_venue_name,
    shelf_venue_address,
    shelf_hours,
    approved_by_moderator
  )
  VALUES (
    v_point_id,
    v_display_geog,
    COALESCE(p_radius_meters, 0),
    p_cache_mode,
    p_cache_format,
    'pending_moderation'::public.cache_status,
    COALESCE(p_is_surprise, FALSE),
    CASE WHEN COALESCE(p_is_surprise, FALSE) THEN NULL ELSE p_public_content_desc END,
    p_hint_text,
    p_shelf_venue_name,
    p_shelf_venue_address,
    p_shelf_hours,
    FALSE
  );

  INSERT INTO public.tea_cache_secrets (
    cache_id,
    exact_location,
    moderator_content_photo_path
  )
  VALUES (
    v_point_id,
    v_exact_geog,
    v_clean_mod_photo_path
  );

  -- Never return exact_location to client
  RETURN jsonb_build_object(
    'ok', TRUE,
    'point_id', v_point_id,
    'display_lng', ST_X(v_display_geog::geometry),
    'display_lat', ST_Y(v_display_geog::geometry),
    'radius_meters', COALESCE(p_radius_meters, 0),
    'cache_status', 'pending_moderation'
  );
END;
$$;

REVOKE ALL ON FUNCTION public.create_tea_cache(TEXT, DOUBLE PRECISION, DOUBLE PRECISION, public.cache_mode, public.cache_format, INT, public.point_visibility, TEXT, BOOLEAN, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_tea_cache(TEXT, DOUBLE PRECISION, DOUBLE PRECISION, public.cache_mode, public.cache_format, INT, public.point_visibility, TEXT, BOOLEAN, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, UUID) TO authenticated, service_role;

-- ============================================================================
-- SECTION 3: Atomic Media Quota Reservation RPC (P1-3, service_role ONLY)
-- Serializes concurrent uploads per user via pg_advisory_xact_lock.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.reserve_media_upload_quota(
  p_user_id UUID,
  p_bucket TEXT,
  p_full_path TEXT,
  p_full_mime TEXT,
  p_full_size BIGINT,
  p_thumb_path TEXT DEFAULT NULL,
  p_thumb_mime TEXT DEFAULT NULL,
  p_thumb_size BIGINT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_is_banned BOOLEAN := FALSE;
  v_trust public.trust_level;
  v_daily_limit INT;
  v_used_today BIGINT := 0;
BEGIN
  IF p_user_id IS NULL OR p_bucket IS NULL OR p_full_path IS NULL OR p_full_mime IS NULL OR p_full_size IS NULL THEN
    RETURN jsonb_build_object('ok', FALSE, 'status', 400, 'error', 'Missing required reservation parameters');
  END IF;

  IF p_bucket NOT IN ('point-photos', 'cache-secrets-media') THEN
    RETURN jsonb_build_object('ok', FALSE, 'status', 400, 'error', 'Unsupported storage bucket');
  END IF;

  IF NOT private.is_safe_storage_object_path(p_full_path)
     OR p_full_size <= 0 OR p_full_size > 2097152 THEN
    RETURN jsonb_build_object('ok', FALSE, 'status', 400, 'error', 'Invalid full image path or size');
  END IF;

  IF p_thumb_path IS NOT NULL AND p_thumb_path <> p_full_path THEN
    IF NOT private.is_safe_storage_object_path(p_thumb_path)
       OR p_thumb_mime IS NULL
       OR p_thumb_size IS NULL OR p_thumb_size <= 0 OR p_thumb_size > 409600 THEN
      RETURN jsonb_build_object('ok', FALSE, 'status', 400, 'error', 'Invalid thumbnail path or size');
    END IF;
  END IF;

  -- Serialize all concurrent quota reservations for this user
  PERFORM pg_advisory_xact_lock(hashtext('media_quota:' || p_user_id::text));

  SELECT COALESCE(umf.is_banned, FALSE)
  INTO v_is_banned
  FROM public.user_moderation_flags umf
  WHERE umf.user_id = p_user_id;

  IF COALESCE(v_is_banned, FALSE) THEN
    RETURN jsonb_build_object('ok', FALSE, 'status', 403, 'error', 'Account is banned');
  END IF;

  SELECT pp.trust_level
  INTO v_trust
  FROM public.public_profiles pp
  WHERE pp.id = p_user_id;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', FALSE, 'status', 403, 'error', 'User profile not found');
  END IF;

  IF p_bucket = 'cache-secrets-media' AND v_trust = 'newcomer'::public.trust_level THEN
    RETURN jsonb_build_object(
      'ok', FALSE,
      'status', 403,
      'error', 'Only trusted members can upload cache secret photos'
    );
  END IF;

  v_daily_limit := CASE
    WHEN v_trust = 'newcomer'::public.trust_level THEN 10
    ELSE 40
  END;

  SELECT COUNT(*)
  INTO v_used_today
  FROM public.media_uploads
  WHERE user_id = p_user_id
    AND created_at >= now() - interval '24 hours'
    AND object_path LIKE '%_full.%';

  IF v_used_today >= v_daily_limit THEN
    RETURN jsonb_build_object(
      'ok', FALSE,
      'status', 429,
      'error', format('Daily photo upload limit reached (%s per 24 hours)', v_daily_limit),
      'daily_limit', v_daily_limit,
      'used_today', v_used_today
    );
  END IF;

  INSERT INTO public.media_uploads (user_id, bucket, object_path, status, size_bytes, mime_type)
  VALUES (
    p_user_id,
    p_bucket,
    p_full_path,
    'pending'::public.media_upload_status,
    p_full_size,
    p_full_mime
  );

  IF p_thumb_path IS NOT NULL AND p_thumb_path <> p_full_path THEN
    INSERT INTO public.media_uploads (user_id, bucket, object_path, status, size_bytes, mime_type)
    VALUES (
      p_user_id,
      p_bucket,
      p_thumb_path,
      'pending'::public.media_upload_status,
      p_thumb_size,
      p_thumb_mime
    );
  END IF;

  RETURN jsonb_build_object(
    'ok', TRUE,
    'trust_level', v_trust,
    'daily_limit', v_daily_limit,
    'used_today', v_used_today + 1
  );
END;
$$;

REVOKE ALL ON FUNCTION public.reserve_media_upload_quota(UUID, TEXT, TEXT, TEXT, BIGINT, TEXT, TEXT, BIGINT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.reserve_media_upload_quota(UUID, TEXT, TEXT, TEXT, BIGINT, TEXT, TEXT, BIGINT) TO service_role;

-- ============================================================================
-- SECTION 4: Supabase Storage Buckets & Listing-Safe Lockdown (P0-1)
-- Note: Do NOT run ALTER TABLE storage.objects (owned by supabase_storage_admin;
--       RLS is already enabled by default on storage.objects).
-- Uploads happen strictly via the `upload-photo` Edge Function using service_role.
-- ============================================================================

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES
  (
    'point-photos',
    'point-photos',
    TRUE,
    2097152,
    ARRAY['image/webp', 'image/jpeg', 'image/png']
  ),
  (
    'cache-secrets-media',
    'cache-secrets-media',
    FALSE,
    2097152,
    ARRAY['image/webp', 'image/jpeg', 'image/png']
  )
ON CONFLICT (id) DO UPDATE
SET
  name = EXCLUDED.name,
  public = EXCLUDED.public,
  file_size_limit = EXCLUDED.file_size_limit,
  allowed_mime_types = EXCLUDED.allowed_mime_types;

-- P0-1: Intentionally NO `FOR SELECT` policy on storage.objects for `point-photos`!
-- Because `point-photos` has `public = TRUE`, CDN reads by unguessable 122-bit UUID path
-- work natively, while omitting any `FOR SELECT` policy on `storage.objects` completely
-- blocks anonymous/authenticated `.list()` enumeration of private/deleted/pending photos
-- and satisfies Supabase Security Advisor (`public_bucket_allows_listing`).
DROP POLICY IF EXISTS point_photos_select_public ON storage.objects;

-- ============================================================================
-- SECTION 5: Updated public.get_map_points(...) with CTE top_points (P2-4)
-- Materializes ORDER BY ... LIMIT 1000 FIRST before LEFT JOIN LATERAL to
-- point_photos, avoiding 29,000+ unnecessary probes over 30,000+ OSM springs!
-- ============================================================================

DROP FUNCTION IF EXISTS public.get_map_points(
  DOUBLE PRECISION,
  DOUBLE PRECISION,
  DOUBLE PRECISION,
  DOUBLE PRECISION,
  public.point_type,
  BOOLEAN,
  BOOLEAN
);

CREATE OR REPLACE FUNCTION public.get_map_points(
  min_lng DOUBLE PRECISION,
  min_lat DOUBLE PRECISION,
  max_lng DOUBLE PRECISION,
  max_lat DOUBLE PRECISION,
  p_type public.point_type DEFAULT NULL,
  p_only_8cha BOOLEAN DEFAULT FALSE,
  p_include_osm BOOLEAN DEFAULT TRUE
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
  latest_ph NUMERIC(3,1),
  cover_thumb_path TEXT,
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
  v_min_lng DOUBLE PRECISION;
  v_max_lng DOUBLE PRECISION;
  v_min_lat DOUBLE PRECISION;
  v_max_lat DOUBLE PRECISION;
BEGIN
  -- NaN-safe bounding box validation
  IF min_lng IS NULL OR min_lat IS NULL OR max_lng IS NULL OR max_lat IS NULL
     OR NOT (min_lng BETWEEN -180.0 AND 180.0)
     OR NOT (max_lng BETWEEN -180.0 AND 180.0)
     OR NOT (min_lat BETWEEN -90.0 AND 90.0)
     OR NOT (max_lat BETWEEN -90.0 AND 90.0)
     OR min_lat > max_lat THEN
    RAISE EXCEPTION 'Invalid bounding box coordinates' USING ERRCODE = '22023';
  END IF;

  IF v_uid IS NOT NULL THEN
    v_is_mod := private.is_current_user_moderator();
    v_has_club := private.has_club_access();
  END IF;

  v_min_lng := min_lng;
  v_max_lng := max_lng;
  v_min_lat := min_lat;
  v_max_lat := max_lat;

  -- Separate branches keep `&& ST_MakeEnvelope(...)` top-level for optimal GiST index scans
  IF v_min_lng <= v_max_lng THEN
    RETURN QUERY
    WITH top_points AS (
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
        spr.latest_ph::NUMERIC(3,1) AS latest_ph,
        sp.heat_level,
        tc.cache_status,
        tc.cache_format,
        tc.radius_meters AS cache_radius_meters,
        p.updated_at,
        (p.editorial_status = 'verified_by_8cha'::public.editorial_status) AS sort_8cha,
        (p.osm_id IS NULL) AS sort_non_osm,
        p.confirmations_count AS sort_confirmations
      FROM public.points p
      LEFT JOIN public.user_moderation_flags umf ON umf.user_id = p.author_id
      LEFT JOIN public.spot_details sp ON sp.point_id = p.id
      LEFT JOIN public.spring_details spr ON spr.point_id = p.id
      LEFT JOIN public.tea_caches tc ON tc.point_id = p.id
      WHERE p.is_deleted = FALSE
        AND p.is_quarantined = FALSE
        AND p.location::geometry && ST_MakeEnvelope(v_min_lng, v_min_lat, v_max_lng, v_max_lat, 4326)
        AND (
          -- Strictly owner-only personal spots
          (p.visibility = 'private'::public.point_visibility AND v_uid IS NOT NULL AND p.author_id = v_uid)
          -- Public points (invisible shadowban + OSM support)
          OR (
            p.visibility = 'public'::public.point_visibility
            AND (
              p.author_id IS NULL
              OR (v_uid IS NOT NULL AND p.author_id = v_uid)
              OR v_is_mod
              OR (COALESCE(umf.is_shadowbanned, FALSE) = FALSE AND COALESCE(umf.is_banned, FALSE) = FALSE)
            )
          )
          -- Club-only points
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
          -- Reserved friends_only (fail-closed to author in v1)
          OR (
            p.visibility = 'friends_only'::public.point_visibility
            AND v_uid IS NOT NULL
            AND p.author_id = v_uid
          )
        )
        AND (p_type IS NULL OR p.point_type = p_type)
        AND (NOT COALESCE(p_only_8cha, FALSE) OR p.editorial_status = 'verified_by_8cha'::public.editorial_status)
        AND (
          COALESCE(p_include_osm, TRUE)
          OR NOT (
            p.osm_id IS NOT NULL
            AND p.confirmations_count = 0
            AND spr.latest_measured_at IS NULL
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
        p.is_partner DESC,
        (p.osm_id IS NULL) DESC,
        p.confirmations_count DESC,
        p.updated_at DESC
      LIMIT 1000
    )
    SELECT
      tp.id,
      tp.point_type,
      tp.visibility,
      tp.editorial_status,
      tp.is_partner,
      tp.partner_tier,
      tp.title,
      tp.lng,
      tp.lat,
      tp.is_osm_raw,
      tp.has_alert,
      tp.latest_ppm,
      tp.latest_ph,
      cover_ph.thumb_path AS cover_thumb_path,
      tp.heat_level,
      tp.cache_status,
      tp.cache_format,
      tp.cache_radius_meters,
      tp.updated_at
    FROM top_points tp
    LEFT JOIN LATERAL (
      SELECT ph.thumb_path
      FROM public.point_photos ph
      LEFT JOIN public.user_moderation_flags ph_umf ON ph_umf.user_id = ph.author_id
      WHERE ph.point_id = tp.id
        AND ph.is_approved = TRUE
        AND ph.is_deleted = FALSE
        AND (
          (v_uid IS NOT NULL AND ph.author_id = v_uid)
          OR v_is_mod
          OR (COALESCE(ph_umf.is_shadowbanned, FALSE) = FALSE AND COALESCE(ph_umf.is_banned, FALSE) = FALSE)
        )
      ORDER BY ph.sort_order ASC, ph.created_at ASC
      LIMIT 1
    ) cover_ph ON TRUE
    ORDER BY
      tp.sort_8cha DESC,
      tp.is_partner DESC,
      tp.sort_non_osm DESC,
      tp.sort_confirmations DESC,
      tp.updated_at DESC;
  ELSE
    -- Antimeridian-crossing viewport (e.g. Russian Far East / Chukotka)
    RETURN QUERY
    WITH top_points AS (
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
        spr.latest_ph::NUMERIC(3,1) AS latest_ph,
        sp.heat_level,
        tc.cache_status,
        tc.cache_format,
        tc.radius_meters AS cache_radius_meters,
        p.updated_at,
        (p.editorial_status = 'verified_by_8cha'::public.editorial_status) AS sort_8cha,
        (p.osm_id IS NULL) AS sort_non_osm,
        p.confirmations_count AS sort_confirmations
      FROM public.points p
      LEFT JOIN public.user_moderation_flags umf ON umf.user_id = p.author_id
      LEFT JOIN public.spot_details sp ON sp.point_id = p.id
      LEFT JOIN public.spring_details spr ON spr.point_id = p.id
      LEFT JOIN public.tea_caches tc ON tc.point_id = p.id
      WHERE p.is_deleted = FALSE
        AND p.is_quarantined = FALSE
        AND (
          p.location::geometry && ST_MakeEnvelope(v_min_lng, v_min_lat, 180.0, v_max_lat, 4326)
          OR p.location::geometry && ST_MakeEnvelope(-180.0, v_min_lat, v_max_lng, v_max_lat, 4326)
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
        AND (p_type IS NULL OR p.point_type = p_type)
        AND (NOT COALESCE(p_only_8cha, FALSE) OR p.editorial_status = 'verified_by_8cha'::public.editorial_status)
        AND (
          COALESCE(p_include_osm, TRUE)
          OR NOT (
            p.osm_id IS NOT NULL
            AND p.confirmations_count = 0
            AND spr.latest_measured_at IS NULL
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
        p.is_partner DESC,
        (p.osm_id IS NULL) DESC,
        p.confirmations_count DESC,
        p.updated_at DESC
      LIMIT 1000
    )
    SELECT
      tp.id,
      tp.point_type,
      tp.visibility,
      tp.editorial_status,
      tp.is_partner,
      tp.partner_tier,
      tp.title,
      tp.lng,
      tp.lat,
      tp.is_osm_raw,
      tp.has_alert,
      tp.latest_ppm,
      tp.latest_ph,
      cover_ph.thumb_path AS cover_thumb_path,
      tp.heat_level,
      tp.cache_status,
      tp.cache_format,
      tp.cache_radius_meters,
      tp.updated_at
    FROM top_points tp
    LEFT JOIN LATERAL (
      SELECT ph.thumb_path
      FROM public.point_photos ph
      LEFT JOIN public.user_moderation_flags ph_umf ON ph_umf.user_id = ph.author_id
      WHERE ph.point_id = tp.id
        AND ph.is_approved = TRUE
        AND ph.is_deleted = FALSE
        AND (
          (v_uid IS NOT NULL AND ph.author_id = v_uid)
          OR v_is_mod
          OR (COALESCE(ph_umf.is_shadowbanned, FALSE) = FALSE AND COALESCE(ph_umf.is_banned, FALSE) = FALSE)
        )
      ORDER BY ph.sort_order ASC, ph.created_at ASC
      LIMIT 1
    ) cover_ph ON TRUE
    ORDER BY
      tp.sort_8cha DESC,
      tp.is_partner DESC,
      tp.sort_non_osm DESC,
      tp.sort_confirmations DESC,
      tp.updated_at DESC;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.get_map_points(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, public.point_type, BOOLEAN, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_map_points(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, public.point_type, BOOLEAN, BOOLEAN) TO anon, authenticated, service_role;

-- ============================================================================
-- SECTION 6: Single-Roundtrip Point Detail RPC (public.get_point_detail)
-- Strictly enforces visibility, shadowban isolation, cache secret exclusion,
-- and date-only anti-stalking privacy on spot_checkins (NEVER returns created_at).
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
  v_photos JSONB;
  v_measurements JSONB;
  v_tea_reviews JSONB;
  v_checkins JSONB;
  v_comments JSONB;
BEGIN
  IF p_point_id IS NULL THEN
    RETURN NULL;
  END IF;

  -- Authoritative visibility gate (private, shadowban, quarantined, unapproved cache, club_only)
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

  -- 2. Spot details (if spot)
  SELECT to_jsonb(sd)
  INTO v_spot_details
  FROM public.spot_details sd
  WHERE sd.point_id = p_point_id;

  -- 3. Spring details (if spring)
  SELECT to_jsonb(spr)
  INTO v_spring_details
  FROM public.spring_details spr
  WHERE spr.point_id = p_point_id;

  -- 4. Tea cache (ONLY safe public columns — strictly excludes secret cache table)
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
    'updated_at', tc.updated_at
  )
  INTO v_tea_cache
  FROM public.tea_caches tc
  WHERE tc.point_id = p_point_id;

  -- 5. Visible photos (limit 20, ordered by sort_order ASC, created_at ASC)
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

  -- 6. Visible spring measurements (limit 30, ordered by created_at DESC)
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

  -- 7. Visible spring tea reviews (limit 50, ordered by created_at DESC)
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

  -- 8. Visible spot check-ins (limit 30, ordered by checked_date DESC, id DESC)
  --    PRIVACY INVARIANT: NEVER expose created_at (minutes/seconds)!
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

  -- 9. Visible comments (limit 50, ordered by created_at ASC)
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
-- SECTION 7: Atomic Spot / Spring Creation RPC (public.create_spot_or_spring)
-- Runs as SECURITY INVOKER so ALL RLS policies, newcomer daily limits, link
-- checks, outlier detection, and atomic media_uploads consumption run natively!
-- ============================================================================

CREATE OR REPLACE FUNCTION public.create_spot_or_spring(
  p_point_type public.point_type,
  p_title TEXT,
  p_lng DOUBLE PRECISION,
  p_lat DOUBLE PRECISION,
  p_visibility public.point_visibility DEFAULT 'public',
  p_description TEXT DEFAULT NULL,
  p_client_uuid UUID DEFAULT NULL,
  -- Spot details (when p_point_type = 'spot')
  p_location_kind public.spot_location_kind DEFAULT 'other',
  p_heat_level public.heat_level DEFAULT 'thermos_only',
  p_silence_level public.silence_level DEFAULT 'calm',
  p_has_table BOOLEAN DEFAULT FALSE,
  p_has_bench BOOLEAN DEFAULT FALSE,
  p_has_shelter BOOLEAN DEFAULT FALSE,
  p_has_wind_protection BOOLEAN DEFAULT FALSE,
  p_has_water_nearby BOOLEAN DEFAULT FALSE,
  p_nearest_spring_id UUID DEFAULT NULL,
  p_has_shop_nearby BOOLEAN DEFAULT FALSE,
  p_seasonality public.seasonality_kind DEFAULT 'all_year',
  -- Spring details + optional initial measurement / tea review (when p_point_type = 'spring')
  p_ses_status public.ses_status DEFAULT 'unknown',
  p_has_contamination_alert BOOLEAN DEFAULT FALSE,
  p_alert_note TEXT DEFAULT NULL,
  p_ppm INTEGER DEFAULT NULL,
  p_ph NUMERIC DEFAULT NULL,
  p_taste_tags TEXT[] DEFAULT '{}'::text[],
  p_measurement_notes TEXT DEFAULT NULL,
  p_tea_category public.tea_category DEFAULT NULL,
  p_tea_name TEXT DEFAULT NULL,
  p_tea_rating public.tea_rating DEFAULT NULL,
  p_tea_review_notes TEXT DEFAULT NULL,
  -- Up to 5 photos: [{"full_path": "...", "thumb_path": "..."}]
  p_photos JSONB DEFAULT '[]'::jsonb
)
RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_caller UUID := (SELECT auth.uid());
  v_existing_id UUID;
  v_point_id UUID;
  v_geog geography(Point, 4326);
  v_photos JSONB := COALESCE(p_photos, '[]'::jsonb);
  v_photo RECORD;
  v_full_path TEXT;
  v_thumb_path TEXT;
  v_taste_tags TEXT[] := COALESCE(p_taste_tags, '{}'::text[]);
  v_clean_desc TEXT;
  v_clean_alert TEXT;
  v_clean_meas_notes TEXT;
  v_clean_tea_name TEXT;
  v_clean_review_notes TEXT;
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF p_point_type IS NULL
     OR p_point_type NOT IN ('spot'::public.point_type, 'spring'::public.point_type) THEN
    RAISE EXCEPTION 'create_spot_or_spring only supports spot or spring' USING ERRCODE = '22023';
  END IF;

  IF p_visibility IS NULL
     OR p_visibility NOT IN ('public'::public.point_visibility, 'private'::public.point_visibility) THEN
    RAISE EXCEPTION 'Visibility must be public or private' USING ERRCODE = '22023';
  END IF;

  -- NaN-safe coordinate validation
  IF p_lng IS NULL OR p_lat IS NULL
     OR NOT (p_lng BETWEEN -180.0 AND 180.0)
     OR NOT (p_lat BETWEEN -90.0 AND 90.0)
     OR (p_lng = 0.0 AND p_lat = 0.0) THEN
    RAISE EXCEPTION 'Invalid coordinates' USING ERRCODE = '22023';
  END IF;

  IF jsonb_typeof(v_photos) <> 'array' THEN
    RAISE EXCEPTION 'p_photos must be a JSON array' USING ERRCODE = '22023';
  END IF;

  IF jsonb_array_length(v_photos) > 5 THEN
    RAISE EXCEPTION 'At most 5 photos can be attached when creating a point' USING ERRCODE = '22023';
  END IF;

  -- Idempotent Outbox replay (strictly scoped to caller's own point)
  IF p_client_uuid IS NOT NULL THEN
    SELECT p.id
    INTO v_existing_id
    FROM public.points p
    WHERE p.client_uuid = p_client_uuid
      AND p.author_id = v_caller;

    IF FOUND THEN
      RETURN jsonb_build_object(
        'ok', TRUE,
        'point_id', v_existing_id,
        'idempotent_replay', TRUE
      );
    END IF;
  END IF;

  v_clean_desc := NULLIF(btrim(COALESCE(p_description, '')), '');
  v_clean_alert := NULLIF(btrim(COALESCE(p_alert_note, '')), '');
  v_clean_meas_notes := NULLIF(btrim(COALESCE(p_measurement_notes, '')), '');
  v_clean_tea_name := NULLIF(btrim(COALESCE(p_tea_name, '')), '');
  v_clean_review_notes := NULLIF(btrim(COALESCE(p_tea_review_notes, '')), '');

  v_geog := ST_SetSRID(ST_MakePoint(p_lng, p_lat), 4326)::geography;

  -- 1. Insert core point (triggers RLS, newcomer rate limits, link checks, coordinate guard)
  INSERT INTO public.points (
    author_id,
    point_type,
    visibility,
    title,
    description,
    location,
    client_uuid
  )
  VALUES (
    v_caller,
    p_point_type,
    p_visibility,
    p_title,
    v_clean_desc,
    v_geog,
    p_client_uuid
  )
  RETURNING id INTO v_point_id;

  -- 2. Insert type-specific details
  IF p_point_type = 'spot'::public.point_type THEN
    INSERT INTO public.spot_details (
      point_id,
      location_kind,
      heat_level,
      silence_level,
      has_table,
      has_bench,
      has_shelter,
      has_wind_protection,
      has_water_nearby,
      nearest_spring_id,
      has_shop_nearby,
      seasonality
    )
    VALUES (
      v_point_id,
      COALESCE(p_location_kind, 'other'::public.spot_location_kind),
      COALESCE(p_heat_level, 'thermos_only'::public.heat_level),
      COALESCE(p_silence_level, 'calm'::public.silence_level),
      COALESCE(p_has_table, FALSE),
      COALESCE(p_has_bench, FALSE),
      COALESCE(p_has_shelter, FALSE),
      COALESCE(p_has_wind_protection, FALSE),
      COALESCE(p_has_water_nearby, FALSE),
      p_nearest_spring_id,
      COALESCE(p_has_shop_nearby, FALSE),
      COALESCE(p_seasonality, 'all_year'::public.seasonality_kind)
    );
  ELSE
    INSERT INTO public.spring_details (
      point_id,
      ses_status,
      has_contamination_alert,
      alert_note
    )
    VALUES (
      v_point_id,
      COALESCE(p_ses_status, 'unknown'::public.ses_status),
      COALESCE(p_has_contamination_alert, FALSE),
      v_clean_alert
    );

    -- Optional initial water measurement (PPM / pH / taste tags / notes)
    IF p_ppm IS NOT NULL
       OR p_ph IS NOT NULL
       OR cardinality(v_taste_tags) > 0
       OR v_clean_meas_notes IS NOT NULL THEN
      INSERT INTO public.spring_measurements (
        point_id,
        author_id,
        ppm,
        ph,
        taste_tags,
        notes,
        client_uuid
      )
      VALUES (
        v_point_id,
        v_caller,
        p_ppm,
        p_ph,
        v_taste_tags,
        v_clean_meas_notes,
        p_client_uuid
      );
    END IF;

    -- Optional initial tea review
    IF p_tea_category IS NOT NULL AND p_tea_rating IS NOT NULL THEN
      INSERT INTO public.spring_tea_reviews (
        point_id,
        author_id,
        tea_category,
        tea_name,
        rating,
        notes,
        client_uuid
      )
      VALUES (
        v_point_id,
        v_caller,
        p_tea_category,
        v_clean_tea_name,
        p_tea_rating,
        v_clean_review_notes,
        p_client_uuid
      );
    END IF;
  END IF;

  -- 3. Attach up to 5 photos (atomically consumed from caller's pending media_uploads!)
  FOR v_photo IN
    SELECT value AS item, (ordinality - 1)::INT AS sort_idx
    FROM jsonb_array_elements(v_photos) WITH ORDINALITY
  LOOP
    IF jsonb_typeof(v_photo.item) <> 'object' THEN
      RAISE EXCEPTION 'Each photo item must be a JSON object with full_path and thumb_path'
        USING ERRCODE = '22023';
    END IF;

    v_full_path := NULLIF(btrim(COALESCE(v_photo.item ->> 'full_path', '')), '');
    v_thumb_path := NULLIF(btrim(COALESCE(v_photo.item ->> 'thumb_path', '')), '');

    IF v_full_path IS NULL OR v_thumb_path IS NULL THEN
      RAISE EXCEPTION 'Each photo requires non-empty full_path and thumb_path'
        USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.point_photos (
      point_id,
      author_id,
      thumb_path,
      full_path,
      sort_order
    )
    VALUES (
      v_point_id,
      v_caller,
      v_thumb_path,
      v_full_path,
      v_photo.sort_idx
    );
  END LOOP;

  RETURN jsonb_build_object(
    'ok', TRUE,
    'point_id', v_point_id,
    'idempotent_replay', FALSE
  );
END;
$$;

REVOKE ALL ON FUNCTION public.create_spot_or_spring(
  public.point_type,
  TEXT,
  DOUBLE PRECISION,
  DOUBLE PRECISION,
  public.point_visibility,
  TEXT,
  UUID,
  public.spot_location_kind,
  public.heat_level,
  public.silence_level,
  BOOLEAN,
  BOOLEAN,
  BOOLEAN,
  BOOLEAN,
  BOOLEAN,
  UUID,
  BOOLEAN,
  public.seasonality_kind,
  public.ses_status,
  BOOLEAN,
  TEXT,
  INTEGER,
  NUMERIC,
  TEXT[],
  TEXT,
  public.tea_category,
  TEXT,
  public.tea_rating,
  TEXT,
  JSONB
) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.create_spot_or_spring(
  public.point_type,
  TEXT,
  DOUBLE PRECISION,
  DOUBLE PRECISION,
  public.point_visibility,
  TEXT,
  UUID,
  public.spot_location_kind,
  public.heat_level,
  public.silence_level,
  BOOLEAN,
  BOOLEAN,
  BOOLEAN,
  BOOLEAN,
  BOOLEAN,
  UUID,
  BOOLEAN,
  public.seasonality_kind,
  public.ses_status,
  BOOLEAN,
  TEXT,
  INTEGER,
  NUMERIC,
  TEXT[],
  TEXT,
  public.tea_category,
  TEXT,
  public.tea_rating,
  TEXT,
  JSONB
) TO authenticated, service_role;
