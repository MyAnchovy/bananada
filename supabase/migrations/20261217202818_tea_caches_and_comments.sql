-- ============================================================================
-- Migration 04: Tea Caches, Isolated Cache Secrets, Finds, Comments & Photos
-- App: «Бананада» (от «Восьмой чаши»)
-- ============================================================================

SET search_path = public, extensions;

-- 1. Cryptographically Strong One-Time Jitter Helper for Radius Caches
-- Offsets exact coordinates by 15%..65% of radius_meters so the true target
-- is never at the center AND always comfortably inside the search circle.
-- Called ONCE at cache creation; display_location is never re-randomized on reads.
CREATE OR REPLACE FUNCTION private.generate_jittered_location(
  p_exact geography,
  p_radius_meters INT
)
RETURNS geography
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_bytes BYTEA;
  v_u1 DOUBLE PRECISION;
  v_u2 DOUBLE PRECISION;
  v_dist DOUBLE PRECISION;
  v_bearing DOUBLE PRECISION;
BEGIN
  IF p_exact IS NULL THEN
    RAISE EXCEPTION 'p_exact cannot be NULL' USING ERRCODE = '22004';
  END IF;

  IF p_radius_meters IS NULL OR p_radius_meters <= 0 THEN
    RETURN p_exact;
  END IF;

  v_bytes := gen_random_bytes(8);

  v_u1 := (
    (get_byte(v_bytes, 0)::BIGINT << 24)
    | (get_byte(v_bytes, 1)::BIGINT << 16)
    | (get_byte(v_bytes, 2)::BIGINT << 8)
    | get_byte(v_bytes, 3)::BIGINT
  )::DOUBLE PRECISION / 4294967296.0;

  v_u2 := (
    (get_byte(v_bytes, 4)::BIGINT << 24)
    | (get_byte(v_bytes, 5)::BIGINT << 16)
    | (get_byte(v_bytes, 6)::BIGINT << 8)
    | get_byte(v_bytes, 7)::BIGINT
  )::DOUBLE PRECISION / 4294967296.0;

  v_dist := p_radius_meters::DOUBLE PRECISION * (0.15 + 0.50 * sqrt(v_u1));
  v_bearing := v_u2 * 2.0 * pi();

  RETURN ST_Project(p_exact, v_dist, v_bearing);
END;
$$;

REVOKE ALL ON FUNCTION private.generate_jittered_location(geography, INT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.generate_jittered_location(geography, INT) TO service_role;

-- 2. Tea Caches Table (1:1 extension for points with point_type = 'cache')
CREATE TABLE public.tea_caches (
  point_id UUID PRIMARY KEY REFERENCES public.points(id) ON DELETE CASCADE,
  display_location geography(Point, 4326) NOT NULL,
  radius_meters INT NOT NULL DEFAULT 0
    CONSTRAINT tea_caches_radius_range CHECK (radius_meters BETWEEN 0 AND 500),
  cache_mode public.cache_mode NOT NULL,
  cache_format public.cache_format NOT NULL,
  cache_status public.cache_status NOT NULL DEFAULT 'pending_moderation',
  is_surprise BOOLEAN NOT NULL DEFAULT FALSE,
  public_content_desc TEXT
    CONSTRAINT tea_caches_public_desc_len CHECK (public_content_desc IS NULL OR char_length(public_content_desc) <= 1000),
  hint_text TEXT
    CONSTRAINT tea_caches_hint_len CHECK (hint_text IS NULL OR char_length(hint_text) <= 1000),
  shelf_venue_name TEXT
    CONSTRAINT tea_caches_shelf_name_len CHECK (shelf_venue_name IS NULL OR char_length(btrim(shelf_venue_name)) BETWEEN 2 AND 150),
  shelf_venue_address TEXT
    CONSTRAINT tea_caches_shelf_addr_len CHECK (shelf_venue_address IS NULL OR char_length(btrim(shelf_venue_address)) BETWEEN 2 AND 300),
  shelf_hours TEXT
    CONSTRAINT tea_caches_shelf_hours_len CHECK (shelf_hours IS NULL OR char_length(shelf_hours) <= 150),
  approved_by_moderator BOOLEAN NOT NULL DEFAULT FALSE,
  approved_by UUID REFERENCES public.public_profiles(id) ON DELETE SET NULL,
  approved_at TIMESTAMPTZ,
  last_verified_at TIMESTAMPTZ,
  not_found_count INT NOT NULL DEFAULT 0
    CONSTRAINT tea_caches_not_found_nonneg CHECK (not_found_count >= 0),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),

  CONSTRAINT tea_caches_format_radius_check CHECK (
    (cache_format IN ('exact_point', 'tea_shelf') AND radius_meters = 0)
    OR (cache_format IN ('radius_photo', 'radius_riddle') AND radius_meters BETWEEN 50 AND 500)
  ),
  CONSTRAINT tea_caches_shelf_venue_required CHECK (
    cache_format <> 'tea_shelf' OR (shelf_venue_name IS NOT NULL AND char_length(btrim(shelf_venue_name)) >= 2)
  ),
  CONSTRAINT tea_caches_approval_status_consistency CHECK (
    approved_by_moderator = TRUE
    OR cache_status IN ('pending_moderation', 'rejected', 'emergency_hidden', 'archived')
  ),
  CONSTRAINT tea_caches_surprise_no_public_spoiler CHECK (
    is_surprise = FALSE OR public_content_desc IS NULL
  )
);

CREATE INDEX tea_caches_display_location_gist_idx
  ON public.tea_caches USING gist (display_location);

CREATE INDEX tea_caches_status_approved_idx
  ON public.tea_caches (cache_status, approved_by_moderator, last_verified_at)
  WHERE approved_by_moderator = TRUE;

CREATE INDEX tea_caches_pending_moderation_idx
  ON public.tea_caches (updated_at DESC)
  WHERE cache_status = 'pending_moderation';

CREATE INDEX tea_caches_approved_by_idx
  ON public.tea_caches (approved_by)
  WHERE approved_by IS NOT NULL;

CREATE TRIGGER trg_tea_caches_updated_at
  BEFORE UPDATE ON public.tea_caches
  FOR EACH ROW
  EXECUTE FUNCTION private.set_updated_at();

-- Narrow SECURITY DEFINER helper: resets caller's own cache back to pending_moderation
-- when its parent points row (title/description/visibility) is edited after approval.
CREATE OR REPLACE FUNCTION private.reset_cache_to_pending_moderation(p_point_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_uid UUID := (SELECT auth.uid());
BEGIN
  IF v_uid IS NULL OR p_point_id IS NULL THEN
    RETURN;
  END IF;

  -- Strictly scoped to caller's own cache point
  IF NOT EXISTS (
    SELECT 1
    FROM public.points p
    WHERE p.id = p_point_id
      AND p.author_id = v_uid
      AND p.point_type = 'cache'::public.point_type
  ) THEN
    RETURN;
  END IF;

  UPDATE public.tea_caches
  SET approved_by_moderator = FALSE,
      approved_by = NULL,
      approved_at = NULL,
      cache_status = 'pending_moderation'::public.cache_status,
      updated_at = now()
  WHERE point_id = p_point_id
    AND cache_status NOT IN ('archived'::public.cache_status, 'emergency_hidden'::public.cache_status)
    AND (
      approved_by_moderator = TRUE
      OR cache_status IN (
        'active'::public.cache_status,
        'stale'::public.cache_status,
        'needs_check'::public.cache_status
      )
    );
END;
$$;

REVOKE ALL ON FUNCTION private.reset_cache_to_pending_moderation(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.reset_cache_to_pending_moderation(UUID) TO authenticated, service_role;

-- Bait-and-switch protection on points UPDATE for caches (SECURITY INVOKER!)
CREATE OR REPLACE FUNCTION private.trg_fn_points_cache_bait_switch_reset()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, extensions
AS $$
BEGIN
  IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin')
     AND NOT private.is_current_user_moderator()
     AND (
       NEW.title IS DISTINCT FROM OLD.title
       OR NEW.description IS DISTINCT FROM OLD.description
       OR NEW.visibility IS DISTINCT FROM OLD.visibility
     ) THEN
    PERFORM private.reset_cache_to_pending_moderation(NEW.id);
  END IF;
  RETURN NULL;
END;
$$;

REVOKE ALL ON FUNCTION private.trg_fn_points_cache_bait_switch_reset() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_points_cache_bait_switch_reset
  AFTER UPDATE OF title, description, visibility ON public.points
  FOR EACH ROW
  WHEN (OLD.point_type = 'cache'::public.point_type)
  EXECUTE FUNCTION private.trg_fn_points_cache_bait_switch_reset();

-- SECURITY INVOKER guard on tea_caches:
--   - Direct client INSERT is unconditionally blocked (use create_tea_cache() RPC)
--   - display_location, cache_format, radius_meters, is_surprise are IMMUTABLE
--   - Author text/mode edits on approved caches automatically reset to pending_moderation!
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
        IF NEW.approved_by_moderator IS DISTINCT FROM OLD.approved_by_moderator
           OR NEW.approved_by IS DISTINCT FROM OLD.approved_by
           OR NEW.approved_at IS DISTINCT FROM OLD.approved_at
           OR NEW.last_verified_at IS DISTINCT FROM OLD.last_verified_at
           OR NEW.not_found_count IS DISTINCT FROM OLD.not_found_count THEN
          RAISE EXCEPTION 'Only moderators can change cache moderation or verification fields'
            USING ERRCODE = '42501';
        END IF;

        -- Authors may only archive their own cache; cannot self-activate or clear emergency_hidden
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

CREATE TRIGGER trg_tea_caches_guard_write
  BEFORE INSERT OR UPDATE ON public.tea_caches
  FOR EACH ROW
  EXECUTE FUNCTION private.guard_tea_caches_write();

-- 3. Tea Cache Secrets (COMPLETELY CLOSED to clients — service_role & SECURITY DEFINER only)
CREATE TABLE public.tea_cache_secrets (
  cache_id UUID PRIMARY KEY REFERENCES public.tea_caches(point_id) ON DELETE CASCADE,
  exact_location geography(Point, 4326),
  moderator_content_photo_path TEXT
    CONSTRAINT tea_cache_secrets_photo_len CHECK (
      moderator_content_photo_path IS NULL OR char_length(moderator_content_photo_path) <= 500
    ),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX tea_cache_secrets_exact_location_gist_idx
  ON public.tea_cache_secrets USING gist (exact_location)
  WHERE exact_location IS NOT NULL;

-- MANDATORY HARD REVOCATION: clients can NEVER touch exact cache coordinates or surprise photos
REVOKE ALL ON TABLE public.tea_cache_secrets FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE public.tea_cache_secrets TO service_role;

-- 4. Tea Cache Finds Log
CREATE TABLE public.cache_finds (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  cache_id UUID NOT NULL REFERENCES public.tea_caches(point_id) ON DELETE CASCADE,
  finder_id UUID NOT NULL REFERENCES public.public_profiles(id) ON DELETE CASCADE,
  action_type public.cache_find_action NOT NULL,
  note TEXT
    CONSTRAINT cache_finds_note_len CHECK (note IS NULL OR char_length(note) <= 1000),
  photo_thumb_path TEXT
    CONSTRAINT cache_finds_thumb_len CHECK (photo_thumb_path IS NULL OR char_length(photo_thumb_path) <= 500),
  photo_full_path TEXT
    CONSTRAINT cache_finds_full_len CHECK (photo_full_path IS NULL OR char_length(photo_full_path) <= 500),
  is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
  client_uuid UUID UNIQUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Non-partial FK indexes
CREATE INDEX cache_finds_cache_created_idx
  ON public.cache_finds (cache_id, created_at DESC);

CREATE INDEX cache_finds_finder_created_idx
  ON public.cache_finds (finder_id, created_at DESC);

CREATE INDEX cache_finds_cache_not_found_idx
  ON public.cache_finds (cache_id, finder_id, created_at DESC)
  WHERE action_type = 'not_found' AND is_deleted = FALSE;

-- Narrow SECURITY DEFINER anti-DoS helper for cache_finds (strictly scoped to auth.uid())
CREATE OR REPLACE FUNCTION private.check_and_lock_cache_find_limits(p_cache_id UUID)
RETURNS VOID
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_uid UUID := (SELECT auth.uid());
  v_trust public.trust_level;
  v_same_cache_24h BIGINT := 0;
  v_total_24h BIGINT := 0;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF private.is_current_user_banned() THEN
    RAISE EXCEPTION 'Account is banned' USING ERRCODE = '42501';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.tea_caches tc
    JOIN public.points p ON p.id = tc.point_id
    WHERE tc.point_id = p_cache_id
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

  -- Serialize per-user cache find submissions to block burst DoS
  PERFORM pg_advisory_xact_lock(hashtext('cache_find_limit:' || v_uid::text));

  v_trust := private.current_user_trust_level();

  -- Limit 1: max 1 find entry per (cache_id, finder_id) in 24h (all rows incl. deleted)
  IF v_trust NOT IN ('keeper'::public.trust_level, 'admin'::public.trust_level) THEN
    SELECT COUNT(*)
    INTO v_same_cache_24h
    FROM public.cache_finds
    WHERE cache_id = p_cache_id
      AND finder_id = v_uid
      AND created_at >= now() - interval '24 hours';

    IF v_same_cache_24h >= 1 THEN
      RAISE EXCEPTION 'You can log at most 1 find entry per tea cache within 24 hours'
        USING ERRCODE = 'P0001';
    END IF;

    -- Limit 2: daily global cap per user (newcomer <= 2/24h, trusted <= 10/24h)
    SELECT COUNT(*)
    INTO v_total_24h
    FROM public.cache_finds
    WHERE finder_id = v_uid
      AND created_at >= now() - interval '24 hours';

    IF v_trust = 'newcomer'::public.trust_level AND v_total_24h >= 2 THEN
      RAISE EXCEPTION 'Daily limit reached: newcomers can log at most 2 cache finds per 24 hours'
        USING ERRCODE = 'P0001';
    ELSIF v_trust = 'trusted'::public.trust_level AND v_total_24h >= 10 THEN
      RAISE EXCEPTION 'Daily limit reached: trusted members can log at most 10 cache finds per 24 hours'
        USING ERRCODE = 'P0001';
    END IF;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION private.check_and_lock_cache_find_limits(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.check_and_lock_cache_find_limits(UUID) TO authenticated, service_role;

-- SECURITY INVOKER guard on cache_finds
CREATE OR REPLACE FUNCTION private.guard_cache_finds_write()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, extensions
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin') THEN
      PERFORM private.check_and_lock_cache_find_limits(NEW.cache_id);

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

      IF NOT private.is_current_user_moderator()
         AND private.current_user_trust_level() = 'newcomer'::public.trust_level
         AND private.contains_link_or_obfuscation(NEW.note) THEN
        RAISE EXCEPTION 'Newcomers cannot include links or handles in cache find notes'
          USING ERRCODE = '42501';
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_cache_finds_write() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_cache_finds_guard_write
  BEFORE INSERT OR UPDATE ON public.cache_finds
  FOR EACH ROW
  EXECUTE FUNCTION private.guard_cache_finds_write();

-- Automatic Cache Lifecycle Trigger on cache_finds INSERT & UPDATE OF is_deleted:
--   - one_time_gift + found_and_kept/found_empty -> archived
--   - exchange + found_and_replenished -> active, resets not_found_count
--   - exchange + found_empty/found_and_kept -> needs_check
--   - 2x distinct trusted+ not_found since last_verified_at -> needs_check
--   - Soft-deleting / restoring not_found recalculates not_found_count cleanly
--   - Shadowbanned / banned finders NEVER alter public cache status!
CREATE OR REPLACE FUNCTION private.handle_cache_find_status()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_cache RECORD;
  v_is_hidden_user BOOLEAN := FALSE;
  v_finder_trust public.trust_level;
  v_nf_count INT := 0;
  v_has_empty_since_verify BOOLEAN := FALSE;
BEGIN
  SELECT point_id, cache_mode, cache_status, approved_by_moderator, last_verified_at
  INTO v_cache
  FROM public.tea_caches
  WHERE point_id = NEW.cache_id
  FOR UPDATE;

  IF NOT FOUND
     OR v_cache.approved_by_moderator = FALSE
     OR v_cache.cache_status NOT IN (
       'active'::public.cache_status,
       'stale'::public.cache_status,
       'needs_check'::public.cache_status
     ) THEN
    RETURN NULL;
  END IF;

  -- On soft-delete / restore of a not_found entry, recalculate not_found_count
  IF TG_OP = 'UPDATE' THEN
    IF NEW.is_deleted IS DISTINCT FROM OLD.is_deleted
       AND NEW.action_type = 'not_found'::public.cache_find_action THEN
      SELECT COUNT(DISTINCT cf.finder_id)::INT
      INTO v_nf_count
      FROM public.cache_finds cf
      JOIN public.public_profiles pp ON pp.id = cf.finder_id
      LEFT JOIN public.user_moderation_flags umf ON umf.user_id = cf.finder_id
      WHERE cf.cache_id = NEW.cache_id
        AND cf.action_type = 'not_found'::public.cache_find_action
        AND cf.is_deleted = FALSE
        AND cf.created_at > COALESCE(v_cache.last_verified_at, '-infinity'::timestamptz)
        AND pp.trust_level >= 'trusted'::public.trust_level
        AND COALESCE(umf.is_shadowbanned, FALSE) = FALSE
        AND COALESCE(umf.is_banned, FALSE) = FALSE;

      SELECT EXISTS (
        SELECT 1
        FROM public.cache_finds cf
        LEFT JOIN public.user_moderation_flags umf ON umf.user_id = cf.finder_id
        WHERE cf.cache_id = NEW.cache_id
          AND cf.is_deleted = FALSE
          AND cf.action_type IN ('found_empty'::public.cache_find_action, 'found_and_kept'::public.cache_find_action)
          AND cf.created_at >= COALESCE(v_cache.last_verified_at, '-infinity'::timestamptz)
          AND COALESCE(umf.is_shadowbanned, FALSE) = FALSE
          AND COALESCE(umf.is_banned, FALSE) = FALSE
      ) INTO v_has_empty_since_verify;

      UPDATE public.tea_caches
      SET not_found_count = v_nf_count,
          cache_status = CASE
            WHEN v_nf_count >= 2 THEN 'needs_check'::public.cache_status
            WHEN cache_status = 'needs_check'::public.cache_status
                 AND v_nf_count < 2
                 AND NOT v_has_empty_since_verify THEN 'active'::public.cache_status
            ELSE cache_status
          END,
          updated_at = now()
      WHERE point_id = NEW.cache_id;
    END IF;
    RETURN NULL;
  END IF;

  -- TG_OP = 'INSERT': ignore shadowbanned / banned finders
  SELECT COALESCE(is_shadowbanned, FALSE) OR COALESCE(is_banned, FALSE)
  INTO v_is_hidden_user
  FROM public.user_moderation_flags
  WHERE user_id = NEW.finder_id;

  IF COALESCE(v_is_hidden_user, FALSE) THEN
    RETURN NULL;
  END IF;

  IF v_cache.cache_mode = 'one_time_gift'::public.cache_mode
     AND NEW.action_type IN ('found_and_kept'::public.cache_find_action, 'found_empty'::public.cache_find_action) THEN
    UPDATE public.tea_caches
    SET cache_status = 'archived',
        last_verified_at = now(),
        not_found_count = 0,
        updated_at = now()
    WHERE point_id = NEW.cache_id;

  ELSIF v_cache.cache_mode = 'exchange'::public.cache_mode
        AND NEW.action_type = 'found_and_replenished'::public.cache_find_action THEN
    UPDATE public.tea_caches
    SET cache_status = 'active',
        last_verified_at = now(),
        not_found_count = 0,
        updated_at = now()
    WHERE point_id = NEW.cache_id;

  ELSIF v_cache.cache_mode = 'exchange'::public.cache_mode
        AND NEW.action_type IN ('found_empty'::public.cache_find_action, 'found_and_kept'::public.cache_find_action) THEN
    UPDATE public.tea_caches
    SET cache_status = 'needs_check',
        last_verified_at = now(),
        updated_at = now()
    WHERE point_id = NEW.cache_id;

  ELSIF NEW.action_type = 'not_found'::public.cache_find_action THEN
    SELECT trust_level INTO v_finder_trust
    FROM public.public_profiles
    WHERE id = NEW.finder_id;

    -- Only trusted+ distinct finders count toward the 2x not_found threshold
    IF v_finder_trust >= 'trusted'::public.trust_level THEN
      SELECT COUNT(DISTINCT cf.finder_id)::INT
      INTO v_nf_count
      FROM public.cache_finds cf
      JOIN public.public_profiles pp ON pp.id = cf.finder_id
      LEFT JOIN public.user_moderation_flags umf ON umf.user_id = cf.finder_id
      WHERE cf.cache_id = NEW.cache_id
        AND cf.action_type = 'not_found'::public.cache_find_action
        AND cf.is_deleted = FALSE
        AND cf.created_at > COALESCE(v_cache.last_verified_at, '-infinity'::timestamptz)
        AND pp.trust_level >= 'trusted'::public.trust_level
        AND COALESCE(umf.is_shadowbanned, FALSE) = FALSE
        AND COALESCE(umf.is_banned, FALSE) = FALSE;

      UPDATE public.tea_caches
      SET not_found_count = v_nf_count,
          cache_status = CASE
            WHEN v_nf_count >= 2 THEN 'needs_check'::public.cache_status
            ELSE cache_status
          END,
          updated_at = now()
      WHERE point_id = NEW.cache_id;
    END IF;
  END IF;

  RETURN NULL;
END;
$$;

REVOKE ALL ON FUNCTION private.handle_cache_find_status() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_cache_finds_update_status
  AFTER INSERT OR UPDATE OF is_deleted ON public.cache_finds
  FOR EACH ROW
  EXECUTE FUNCTION private.handle_cache_find_status();

-- Batch TTL helper (for pg_cron / scheduled Edge Function): marks 60d inactive caches as stale
CREATE OR REPLACE FUNCTION private.mark_stale_tea_caches()
RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_updated INT;
BEGIN
  UPDATE public.tea_caches
  SET cache_status = 'stale',
      updated_at = now()
  WHERE approved_by_moderator = TRUE
    AND cache_status = 'active'
    AND COALESCE(last_verified_at, approved_at, updated_at) < now() - interval '60 days';

  GET DIAGNOSTICS v_updated = ROW_COUNT;
  RETURN v_updated;
END;
$$;

REVOKE ALL ON FUNCTION private.mark_stale_tea_caches() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.mark_stale_tea_caches() TO service_role;

-- 5. Comments Table (plain-text UGC, no photos on comments)
CREATE TABLE public.comments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  point_id UUID NOT NULL REFERENCES public.points(id) ON DELETE CASCADE,
  author_id UUID NOT NULL REFERENCES public.public_profiles(id) ON DELETE CASCADE,
  body TEXT NOT NULL
    CONSTRAINT comments_body_len CHECK (char_length(btrim(body)) BETWEEN 1 AND 1000),
  is_quarantined BOOLEAN NOT NULL DEFAULT FALSE,
  is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
  client_uuid UUID UNIQUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Non-partial FK indexes
CREATE INDEX comments_point_created_idx
  ON public.comments (point_id, created_at ASC);

CREATE INDEX comments_author_created_idx
  ON public.comments (author_id, created_at DESC);

CREATE TRIGGER trg_comments_updated_at
  BEFORE UPDATE ON public.comments
  FOR EACH ROW
  EXECUTE FUNCTION private.set_updated_at();

-- SECURITY INVOKER guard on comments
CREATE OR REPLACE FUNCTION private.guard_comments_write()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, extensions
AS $$
BEGIN
  IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin') THEN
    IF TG_OP = 'INSERT' THEN
      NEW.is_quarantined := FALSE;
      NEW.is_deleted := FALSE;
    ELSIF TG_OP = 'UPDATE' THEN
      IF NEW.id IS DISTINCT FROM OLD.id
         OR NEW.point_id IS DISTINCT FROM OLD.point_id
         OR NEW.author_id IS DISTINCT FROM OLD.author_id
         OR NEW.client_uuid IS DISTINCT FROM OLD.client_uuid
         OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
        RAISE EXCEPTION 'Cannot modify immutable comment fields' USING ERRCODE = '42501';
      END IF;

      IF NEW.is_quarantined IS DISTINCT FROM OLD.is_quarantined
         AND NOT private.is_current_user_moderator() THEN
        RAISE EXCEPTION 'Only moderators can change comment quarantine status' USING ERRCODE = '42501';
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_comments_write() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_comments_guard_write
  BEFORE INSERT OR UPDATE ON public.comments
  FOR EACH ROW
  EXECUTE FUNCTION private.guard_comments_write();

-- 6. Point Photos Table (WebP thumb + full paths after server EXIF-stripping pipeline)
CREATE TABLE public.point_photos (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  point_id UUID NOT NULL REFERENCES public.points(id) ON DELETE CASCADE,
  author_id UUID NOT NULL REFERENCES public.public_profiles(id) ON DELETE CASCADE,
  thumb_path TEXT NOT NULL
    CONSTRAINT point_photos_thumb_len CHECK (char_length(btrim(thumb_path)) BETWEEN 1 AND 500),
  full_path TEXT NOT NULL
    CONSTRAINT point_photos_full_len CHECK (char_length(btrim(full_path)) BETWEEN 1 AND 500),
  sort_order INT NOT NULL DEFAULT 0
    CONSTRAINT point_photos_sort_order_range CHECK (sort_order BETWEEN 0 AND 100),
  is_approved BOOLEAN NOT NULL DEFAULT TRUE,
  is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Non-partial FK indexes
CREATE INDEX point_photos_point_sort_idx
  ON public.point_photos (point_id, sort_order ASC, created_at ASC);

CREATE INDEX point_photos_author_created_idx
  ON public.point_photos (author_id, created_at DESC);

-- SECURITY INVOKER guard on point_photos:
--   - Blocks non-author/non-moderator from adding photos to cache or teahouse points
--   - Protects immutable fields & moderator-only is_approved flag
--   - Note: media_uploads pending->attached pipeline check is attached in Migration 05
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

      NEW.is_approved := TRUE;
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

CREATE TRIGGER trg_point_photos_guard_write
  BEFORE INSERT OR UPDATE ON public.point_photos
  FOR EACH ROW
  EXECUTE FUNCTION private.guard_point_photos_write();
