-- ============================================================================
-- Migration 03: Points, Tea Spots, Springs, Water Measurements, Reviews & Check-ins
-- App: «Бананада» (от «Восьмой чаши»)
-- ============================================================================

SET search_path = public, extensions;

-- 1. Core Geo Points Table
CREATE TABLE public.points (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  author_id UUID REFERENCES public.public_profiles(id) ON DELETE SET NULL,
  point_type public.point_type NOT NULL,
  visibility public.point_visibility NOT NULL DEFAULT 'public',
  editorial_status public.editorial_status NOT NULL DEFAULT 'none',
  is_partner BOOLEAN NOT NULL DEFAULT FALSE,
  partner_tier public.partner_tier NOT NULL DEFAULT 'none',
  title TEXT NOT NULL
    CONSTRAINT points_title_len CHECK (char_length(btrim(title)) BETWEEN 2 AND 120),
  description TEXT
    CONSTRAINT points_description_len CHECK (description IS NULL OR char_length(description) <= 2000),
  location geography(Point, 4326) NOT NULL,
  osm_id TEXT UNIQUE
    CONSTRAINT points_osm_id_len CHECK (osm_id IS NULL OR char_length(osm_id) <= 64),
  client_uuid UUID UNIQUE,
  confirmations_count INT NOT NULL DEFAULT 0
    CONSTRAINT points_confirmations_nonneg CHECK (confirmations_count >= 0),
  is_quarantined BOOLEAN NOT NULL DEFAULT FALSE,
  is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),

  CONSTRAINT points_partner_tier_consistency CHECK (
    (is_partner = FALSE AND partner_tier = 'none')
    OR (is_partner = TRUE AND partner_tier <> 'none')
  ),
  CONSTRAINT points_cache_visibility_check CHECK (
    point_type <> 'cache' OR visibility IN ('public', 'club_only')
  ),
  CONSTRAINT points_osm_must_be_public CHECK (
    osm_id IS NULL OR visibility = 'public'
  )
);

-- Spatial, Trigram, Partial & FK Indexes on points
CREATE INDEX points_location_gist_idx
  ON public.points USING gist (location);

-- Functional planar-geometry GiST index for ultra-fast ST_MakeEnvelope viewport queries at any zoom
CREATE INDEX points_location_geom_gist_idx
  ON public.points USING gist ((location::geometry))
  WHERE is_deleted = FALSE AND is_quarantined = FALSE;

CREATE INDEX points_title_trgm_idx
  ON public.points USING gin (title gin_trgm_ops);

CREATE INDEX points_author_id_idx
  ON public.points (author_id);

CREATE INDEX points_active_public_type_editorial_idx
  ON public.points (point_type, editorial_status, created_at DESC)
  WHERE visibility = 'public' AND is_deleted = FALSE AND is_quarantined = FALSE;

-- Dedicated partial GiST index strictly for 25m duplicate check on public spots & springs
CREATE INDEX points_active_public_spot_spring_gist_idx
  ON public.points USING gist (location)
  WHERE visibility = 'public'
    AND is_deleted = FALSE
    AND is_quarantined = FALSE
    AND point_type IN ('spot', 'spring');

CREATE INDEX points_author_private_idx
  ON public.points (author_id, created_at DESC)
  WHERE visibility = 'private' AND is_deleted = FALSE;

CREATE INDEX points_author_non_private_recent_idx
  ON public.points (author_id, created_at DESC)
  WHERE visibility <> 'private';

CREATE INDEX points_osm_springs_idx
  ON public.points (point_type)
  WHERE osm_id IS NOT NULL AND is_deleted = FALSE;

CREATE TRIGGER trg_points_updated_at
  BEFORE UPDATE ON public.points
  FOR EACH ROW
  EXECUTE FUNCTION private.set_updated_at();

-- Coordinate validation & protected column guard on points (SECURITY INVOKER so current_user is real!)
CREATE OR REPLACE FUNCTION private.guard_points_write()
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
  v_lng := ST_X(NEW.location::geometry);
  v_lat := ST_Y(NEW.location::geometry);

  -- NaN-safe coordinate validation (rejects NULL, NaN, +/-Infinity, out-of-range, and Null Island)
  IF v_lng IS NULL OR v_lat IS NULL
     OR NOT (v_lng BETWEEN -180.0 AND 180.0)
     OR NOT (v_lat BETWEEN -90.0 AND 90.0)
     OR (v_lng = 0.0 AND v_lat = 0.0) THEN
    RAISE EXCEPTION 'Invalid point coordinates' USING ERRCODE = '22023';
  END IF;

  IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin') THEN
    v_is_mod := private.is_current_user_moderator();

    IF TG_OP = 'INSERT' THEN
      IF NEW.point_type = 'cache'::public.point_type THEN
        RAISE EXCEPTION 'Tea caches must be created via create_tea_cache() RPC' USING ERRCODE = '42501';
      END IF;
      IF NEW.editorial_status <> 'none' THEN
        RAISE EXCEPTION 'Cannot set editorial_status directly' USING ERRCODE = '42501';
      END IF;
      IF NEW.is_partner = TRUE OR NEW.partner_tier <> 'none' THEN
        RAISE EXCEPTION 'Cannot set partner fields directly' USING ERRCODE = '42501';
      END IF;
      IF NEW.osm_id IS NOT NULL THEN
        RAISE EXCEPTION 'Cannot set osm_id directly' USING ERRCODE = '42501';
      END IF;
      IF NEW.confirmations_count <> 0 THEN
        RAISE EXCEPTION 'confirmations_count must start at 0' USING ERRCODE = '42501';
      END IF;
      IF NEW.is_quarantined = TRUE OR NEW.is_deleted = TRUE THEN
        RAISE EXCEPTION 'New points must start active and non-deleted' USING ERRCODE = '42501';
      END IF;

    ELSIF TG_OP = 'UPDATE' THEN
      IF NEW.id IS DISTINCT FROM OLD.id
         OR NEW.author_id IS DISTINCT FROM OLD.author_id
         OR NEW.point_type IS DISTINCT FROM OLD.point_type
         OR NEW.editorial_status IS DISTINCT FROM OLD.editorial_status
         OR NEW.is_partner IS DISTINCT FROM OLD.is_partner
         OR NEW.partner_tier IS DISTINCT FROM OLD.partner_tier
         OR NEW.osm_id IS DISTINCT FROM OLD.osm_id
         OR NEW.confirmations_count IS DISTINCT FROM OLD.confirmations_count
         OR NEW.client_uuid IS DISTINCT FROM OLD.client_uuid
         OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
        RAISE EXCEPTION 'Cannot modify protected point columns directly' USING ERRCODE = '42501';
      END IF;

      -- Only moderators/admins may toggle quarantine status directly
      IF NEW.is_quarantined IS DISTINCT FROM OLD.is_quarantined AND NOT v_is_mod THEN
        RAISE EXCEPTION 'Only moderators can change quarantine status' USING ERRCODE = '42501';
      END IF;

      -- Protect verified_by_8cha and partner points from deletion or hiding by non-moderators
      IF NOT v_is_mod
         AND (
           OLD.editorial_status = 'verified_by_8cha'::public.editorial_status
           OR OLD.is_partner = TRUE
         )
         AND (
           NEW.is_deleted = TRUE
           OR NEW.visibility = 'private'::public.point_visibility
         ) THEN
        RAISE EXCEPTION 'Cannot delete or hide verified_by_8cha or partner points' USING ERRCODE = '42501';
      END IF;

      -- Prevent moving cache coordinates directly after creation (protects radius jitter integrity)
      IF OLD.point_type = 'cache'::public.point_type AND NEW.location IS DISTINCT FROM OLD.location THEN
        RAISE EXCEPTION 'Cannot move tea cache coordinates directly' USING ERRCODE = '42501';
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_points_write() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_points_guard_write
  BEFORE INSERT OR UPDATE ON public.points
  FOR EACH ROW
  EXECUTE FUNCTION private.guard_points_write();

-- 2. Spot Details (1:1 extension for point_type = 'spot')
CREATE TABLE public.spot_details (
  point_id UUID PRIMARY KEY REFERENCES public.points(id) ON DELETE CASCADE,
  location_kind public.spot_location_kind NOT NULL DEFAULT 'other',
  heat_level public.heat_level NOT NULL DEFAULT 'thermos_only',
  silence_level public.silence_level NOT NULL DEFAULT 'calm',
  has_table BOOLEAN NOT NULL DEFAULT FALSE,
  has_bench BOOLEAN NOT NULL DEFAULT FALSE,
  has_shelter BOOLEAN NOT NULL DEFAULT FALSE,
  has_wind_protection BOOLEAN NOT NULL DEFAULT FALSE,
  has_water_nearby BOOLEAN NOT NULL DEFAULT FALSE,
  nearest_spring_id UUID REFERENCES public.points(id) ON DELETE SET NULL,
  has_shop_nearby BOOLEAN NOT NULL DEFAULT FALSE,
  seasonality public.seasonality_kind NOT NULL DEFAULT 'all_year',
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),

  CONSTRAINT spot_details_not_self_spring CHECK (
    nearest_spring_id IS NULL OR nearest_spring_id <> point_id
  )
);

CREATE INDEX spot_details_nearest_spring_id_idx
  ON public.spot_details (nearest_spring_id)
  WHERE nearest_spring_id IS NOT NULL;

CREATE INDEX spot_details_heat_silence_idx
  ON public.spot_details (heat_level, silence_level);

CREATE TRIGGER trg_spot_details_updated_at
  BEFORE UPDATE ON public.spot_details
  FOR EACH ROW
  EXECUTE FUNCTION private.set_updated_at();

CREATE OR REPLACE FUNCTION private.validate_spot_details_refs()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.points
    WHERE id = NEW.point_id AND point_type = 'spot'::public.point_type
  ) THEN
    RAISE EXCEPTION 'spot_details.point_id must reference a point of type spot' USING ERRCODE = '23514';
  END IF;

  IF NEW.nearest_spring_id IS NOT NULL THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.points
      WHERE id = NEW.nearest_spring_id
        AND point_type = 'spring'::public.point_type
        AND visibility = 'public'::public.point_visibility
        AND is_deleted = FALSE
        AND is_quarantined = FALSE
    ) THEN
      RAISE EXCEPTION 'spot_details.nearest_spring_id must reference an active public non-quarantined spring'
        USING ERRCODE = '23514';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.validate_spot_details_refs() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_spot_details_validate_refs
  BEFORE INSERT OR UPDATE OF point_id, nearest_spring_id ON public.spot_details
  FOR EACH ROW
  EXECUTE FUNCTION private.validate_spot_details_refs();

-- 3. Spring Details (1:1 extension for point_type = 'spring')
CREATE TABLE public.spring_details (
  point_id UUID PRIMARY KEY REFERENCES public.points(id) ON DELETE CASCADE,
  ses_status public.ses_status NOT NULL DEFAULT 'unknown',
  has_contamination_alert BOOLEAN NOT NULL DEFAULT FALSE,
  alert_note TEXT
    CONSTRAINT spring_details_alert_note_len CHECK (alert_note IS NULL OR char_length(alert_note) <= 500),
  latest_ppm public.ppm_value,
  latest_ph public.ph_value,
  latest_measured_at TIMESTAMPTZ,
  best_teas_summary JSONB NOT NULL DEFAULT '{}'::jsonb
    CONSTRAINT spring_details_best_teas_is_object CHECK (jsonb_typeof(best_teas_summary) = 'object'),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX spring_details_latest_ppm_idx
  ON public.spring_details (latest_ppm)
  WHERE latest_ppm IS NOT NULL;

CREATE INDEX spring_details_alert_idx
  ON public.spring_details (point_id)
  WHERE has_contamination_alert = TRUE;

CREATE INDEX spring_details_best_teas_gin_idx
  ON public.spring_details USING gin (best_teas_summary);

CREATE TRIGGER trg_spring_details_updated_at
  BEFORE UPDATE ON public.spring_details
  FOR EACH ROW
  EXECUTE FUNCTION private.set_updated_at();

-- SECURITY INVOKER so current_user reliably distinguishes clients from triggers/service_role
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

CREATE TRIGGER trg_spring_details_guard_write
  BEFORE INSERT OR UPDATE ON public.spring_details
  FOR EACH ROW
  EXECUTE FUNCTION private.guard_spring_details_write();

-- 4. Spring Water Measurements (PPM & pH optional!)
CREATE TABLE public.spring_measurements (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  point_id UUID NOT NULL REFERENCES public.points(id) ON DELETE CASCADE,
  author_id UUID NOT NULL REFERENCES public.public_profiles(id) ON DELETE CASCADE,
  ppm public.ppm_value,
  ph public.ph_value,
  taste_tags TEXT[] NOT NULL DEFAULT '{}'::text[]
    CONSTRAINT spring_measurements_taste_tags_len CHECK (cardinality(taste_tags) <= 10),
  notes TEXT
    CONSTRAINT spring_measurements_notes_len CHECK (notes IS NULL OR char_length(notes) <= 1000),
  is_outlier BOOLEAN NOT NULL DEFAULT FALSE,
  is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
  client_uuid UUID UNIQUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),

  CONSTRAINT spring_measurements_non_empty CHECK (
    ppm IS NOT NULL
    OR ph IS NOT NULL
    OR cardinality(taste_tags) > 0
    OR (notes IS NOT NULL AND char_length(btrim(notes)) > 0)
  )
);

-- Non-partial FK indexes for fast JOINs and ON DELETE CASCADE
CREATE INDEX spring_measurements_point_created_idx
  ON public.spring_measurements (point_id, created_at DESC);

CREATE INDEX spring_measurements_author_created_idx
  ON public.spring_measurements (author_id, created_at DESC);

CREATE INDEX spring_measurements_taste_tags_gin_idx
  ON public.spring_measurements USING gin (taste_tags);

-- Narrow SECURITY DEFINER helper for newcomer PPM outlier detection (scoped to auth.uid())
CREATE OR REPLACE FUNCTION private.is_newcomer_ppm_outlier(
  p_point_id UUID,
  p_ppm INTEGER
)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_trust public.trust_level;
  v_count BIGINT;
  v_median DOUBLE PRECISION;
BEGIN
  IF p_point_id IS NULL OR p_ppm IS NULL THEN
    RETURN FALSE;
  END IF;

  v_trust := private.current_user_trust_level();
  IF v_trust IS DISTINCT FROM 'newcomer'::public.trust_level THEN
    RETURN FALSE;
  END IF;

  SELECT
    COUNT(*),
    percentile_cont(0.5) WITHIN GROUP (ORDER BY sm.ppm)
  INTO v_count, v_median
  FROM public.spring_measurements sm
  LEFT JOIN public.user_moderation_flags umf ON umf.user_id = sm.author_id
  WHERE sm.point_id = p_point_id
    AND sm.ppm IS NOT NULL
    AND sm.is_deleted = FALSE
    AND sm.is_outlier = FALSE
    AND COALESCE(umf.is_shadowbanned, FALSE) = FALSE
    AND COALESCE(umf.is_banned, FALSE) = FALSE;

  RETURN (
    v_count >= 3
    AND v_median IS NOT NULL
    AND abs(p_ppm::DOUBLE PRECISION - v_median) > greatest(v_median * 2.0, 250.0)
  );
END;
$$;

REVOKE ALL ON FUNCTION private.is_newcomer_ppm_outlier(UUID, INTEGER) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_newcomer_ppm_outlier(UUID, INTEGER) TO authenticated, service_role;

-- SECURITY INVOKER guard on spring_measurements:
--   - Sets is_outlier strictly server-side on INSERT
--   - Makes ppm and ph IMMUTABLE on UPDATE for non-moderators (closes outlier bypass!)
--   - Blocks links/obfuscation in notes for newcomers
CREATE OR REPLACE FUNCTION private.guard_spring_measurements_write()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, extensions
AS $$
DECLARE
  v_is_mod BOOLEAN := FALSE;
BEGIN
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
         AND private.contains_link_or_obfuscation(NEW.notes) THEN
        RAISE EXCEPTION 'Newcomers cannot include links or handles in measurement notes'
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
           AND private.contains_link_or_obfuscation(NEW.notes) THEN
          RAISE EXCEPTION 'Newcomers cannot include links or handles in measurement notes'
            USING ERRCODE = '42501';
        END IF;
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_spring_measurements_write() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_spring_measurements_guard_write
  BEFORE INSERT OR UPDATE ON public.spring_measurements
  FOR EACH ROW
  EXECUTE FUNCTION private.guard_spring_measurements_write();

-- Recompute cached latest_ppm / latest_ph / latest_measured_at on spring_details,
-- EXCLUDING shadowbanned & banned users and outliers!
-- latest_measured_at reflects MAX(created_at) across ALL valid measurements (including taste-only).
CREATE OR REPLACE FUNCTION private.recompute_spring_metrics(p_point_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_latest_ppm public.ppm_value;
  v_latest_ph public.ph_value;
  v_latest_at TIMESTAMPTZ;
BEGIN
  IF p_point_id IS NULL THEN
    RETURN;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.points
    WHERE id = p_point_id AND point_type = 'spring'::public.point_type
  ) THEN
    RETURN;
  END IF;

  -- Ensure spring_details row exists (e.g. for OSM-imported springs getting their first measurement)
  INSERT INTO public.spring_details (point_id)
  VALUES (p_point_id)
  ON CONFLICT (point_id) DO NOTHING;

  SELECT sm.ppm
  INTO v_latest_ppm
  FROM public.spring_measurements sm
  LEFT JOIN public.user_moderation_flags umf ON umf.user_id = sm.author_id
  WHERE sm.point_id = p_point_id
    AND sm.ppm IS NOT NULL
    AND sm.is_deleted = FALSE
    AND sm.is_outlier = FALSE
    AND COALESCE(umf.is_shadowbanned, FALSE) = FALSE
    AND COALESCE(umf.is_banned, FALSE) = FALSE
  ORDER BY sm.created_at DESC
  LIMIT 1;

  SELECT sm.ph
  INTO v_latest_ph
  FROM public.spring_measurements sm
  LEFT JOIN public.user_moderation_flags umf ON umf.user_id = sm.author_id
  WHERE sm.point_id = p_point_id
    AND sm.ph IS NOT NULL
    AND sm.is_deleted = FALSE
    AND sm.is_outlier = FALSE
    AND COALESCE(umf.is_shadowbanned, FALSE) = FALSE
    AND COALESCE(umf.is_banned, FALSE) = FALSE
  ORDER BY sm.created_at DESC
  LIMIT 1;

  -- Track latest valid measurement timestamp including taste-only reports without PPM/pH
  SELECT MAX(sm.created_at)
  INTO v_latest_at
  FROM public.spring_measurements sm
  LEFT JOIN public.user_moderation_flags umf ON umf.user_id = sm.author_id
  WHERE sm.point_id = p_point_id
    AND sm.is_deleted = FALSE
    AND sm.is_outlier = FALSE
    AND COALESCE(umf.is_shadowbanned, FALSE) = FALSE
    AND COALESCE(umf.is_banned, FALSE) = FALSE;

  UPDATE public.spring_details
  SET latest_ppm = v_latest_ppm,
      latest_ph = v_latest_ph,
      latest_measured_at = v_latest_at,
      updated_at = now()
  WHERE point_id = p_point_id;
END;
$$;

REVOKE ALL ON FUNCTION private.recompute_spring_metrics(UUID) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.trg_fn_refresh_spring_metrics()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    PERFORM private.recompute_spring_metrics(OLD.point_id);
  ELSE
    PERFORM private.recompute_spring_metrics(NEW.point_id);
    IF TG_OP = 'UPDATE' AND OLD.point_id IS DISTINCT FROM NEW.point_id THEN
      PERFORM private.recompute_spring_metrics(OLD.point_id);
    END IF;
  END IF;
  RETURN NULL;
END;
$$;

REVOKE ALL ON FUNCTION private.trg_fn_refresh_spring_metrics() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_spring_measurements_refresh_details
  AFTER INSERT OR UPDATE OF ppm, ph, is_outlier, is_deleted OR DELETE
  ON public.spring_measurements
  FOR EACH ROW
  EXECUTE FUNCTION private.trg_fn_refresh_spring_metrics();

-- 5. Spring Tea Reviews (9 tea categories + other)
CREATE TABLE public.spring_tea_reviews (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  point_id UUID NOT NULL REFERENCES public.points(id) ON DELETE CASCADE,
  author_id UUID NOT NULL REFERENCES public.public_profiles(id) ON DELETE CASCADE,
  tea_category public.tea_category NOT NULL,
  tea_name TEXT
    CONSTRAINT spring_tea_reviews_tea_name_len CHECK (tea_name IS NULL OR char_length(btrim(tea_name)) BETWEEN 1 AND 120),
  rating public.tea_rating NOT NULL,
  notes TEXT
    CONSTRAINT spring_tea_reviews_notes_len CHECK (notes IS NULL OR char_length(notes) <= 1000),
  is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
  client_uuid UUID UNIQUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX spring_tea_reviews_point_cat_created_idx
  ON public.spring_tea_reviews (point_id, tea_category, created_at DESC);

CREATE INDEX spring_tea_reviews_author_created_idx
  ON public.spring_tea_reviews (author_id, created_at DESC);

-- SECURITY INVOKER guard on spring_tea_reviews
CREATE OR REPLACE FUNCTION private.guard_spring_tea_reviews_write()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, extensions
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.points
      WHERE id = NEW.point_id AND point_type = 'spring'::public.point_type AND is_deleted = FALSE
    ) THEN
      RAISE EXCEPTION 'spring_tea_reviews.point_id must reference an active spring' USING ERRCODE = '23514';
    END IF;

    IF current_user NOT IN ('postgres', 'service_role', 'supabase_admin') THEN
      IF private.is_current_user_banned() THEN
        RAISE EXCEPTION 'Account is banned' USING ERRCODE = '42501';
      END IF;

      IF private.current_user_trust_level() = 'newcomer'::public.trust_level
         AND (
           private.contains_link_or_obfuscation(NEW.tea_name)
           OR private.contains_link_or_obfuscation(NEW.notes)
         ) THEN
        RAISE EXCEPTION 'Newcomers cannot include links or handles in tea reviews'
          USING ERRCODE = '42501';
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
         OR NEW.client_uuid IS DISTINCT FROM OLD.client_uuid
         OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
        RAISE EXCEPTION 'Cannot modify immutable tea review fields' USING ERRCODE = '42501';
      END IF;

      IF NOT private.is_current_user_moderator()
         AND private.current_user_trust_level() = 'newcomer'::public.trust_level
         AND (
           private.contains_link_or_obfuscation(NEW.tea_name)
           OR private.contains_link_or_obfuscation(NEW.notes)
         ) THEN
        RAISE EXCEPTION 'Newcomers cannot include links or handles in tea reviews'
          USING ERRCODE = '42501';
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_spring_tea_reviews_write() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_spring_tea_reviews_guard_write
  BEFORE INSERT OR UPDATE ON public.spring_tea_reviews
  FOR EACH ROW
  EXECUTE FUNCTION private.guard_spring_tea_reviews_write();

-- Recompute cached best_teas_summary JSONB on spring_details, EXCLUDING shadowbanned & banned users
CREATE OR REPLACE FUNCTION private.recompute_spring_tea_summary(p_point_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_summary JSONB;
BEGIN
  IF p_point_id IS NULL THEN
    RETURN;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.points
    WHERE id = p_point_id AND point_type = 'spring'::public.point_type
  ) THEN
    RETURN;
  END IF;

  INSERT INTO public.spring_details (point_id)
  VALUES (p_point_id)
  ON CONFLICT (point_id) DO NOTHING;

  SELECT COALESCE(
    jsonb_object_agg(
      agg.tea_category::text,
      jsonb_build_object(
        'excellent', agg.excellent_cnt,
        'good', agg.good_cnt,
        'poor', agg.poor_cnt,
        'total', agg.total_cnt
      )
    ),
    '{}'::jsonb
  )
  INTO v_summary
  FROM (
    SELECT
      r.tea_category,
      COUNT(*) FILTER (WHERE r.rating = 'excellent') AS excellent_cnt,
      COUNT(*) FILTER (WHERE r.rating = 'good') AS good_cnt,
      COUNT(*) FILTER (WHERE r.rating = 'poor') AS poor_cnt,
      COUNT(*) AS total_cnt
    FROM public.spring_tea_reviews r
    LEFT JOIN public.user_moderation_flags umf ON umf.user_id = r.author_id
    WHERE r.point_id = p_point_id
      AND r.is_deleted = FALSE
      AND COALESCE(umf.is_shadowbanned, FALSE) = FALSE
      AND COALESCE(umf.is_banned, FALSE) = FALSE
    GROUP BY r.tea_category
  ) agg;

  UPDATE public.spring_details
  SET best_teas_summary = v_summary,
      updated_at = now()
  WHERE point_id = p_point_id;
END;
$$;

REVOKE ALL ON FUNCTION private.recompute_spring_tea_summary(UUID) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.trg_fn_refresh_spring_tea_summary()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    PERFORM private.recompute_spring_tea_summary(OLD.point_id);
  ELSE
    PERFORM private.recompute_spring_tea_summary(NEW.point_id);
    IF TG_OP = 'UPDATE' AND OLD.point_id IS DISTINCT FROM NEW.point_id THEN
      PERFORM private.recompute_spring_tea_summary(OLD.point_id);
    END IF;
  END IF;
  RETURN NULL;
END;
$$;

REVOKE ALL ON FUNCTION private.trg_fn_refresh_spring_tea_summary() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_spring_tea_reviews_refresh_summary
  AFTER INSERT OR UPDATE OF tea_category, rating, is_deleted OR DELETE
  ON public.spring_tea_reviews
  FOR EACH ROW
  EXECUTE FUNCTION private.trg_fn_refresh_spring_tea_summary();

-- Immediately recompute affected spring caches on INSERT or UPDATE of shadowban/ban flags
CREATE OR REPLACE FUNCTION private.sync_springs_on_moderation_change()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_point_id UUID;
  v_should_sync BOOLEAN := FALSE;
BEGIN
  IF TG_OP = 'INSERT' THEN
    v_should_sync := (NEW.is_shadowbanned = TRUE OR NEW.is_banned = TRUE);
  ELSIF TG_OP = 'UPDATE' THEN
    v_should_sync := (
      NEW.is_shadowbanned IS DISTINCT FROM OLD.is_shadowbanned
      OR NEW.is_banned IS DISTINCT FROM OLD.is_banned
    );
  END IF;

  IF v_should_sync THEN
    FOR v_point_id IN
      SELECT DISTINCT point_id FROM public.spring_measurements WHERE author_id = NEW.user_id
    LOOP
      PERFORM private.recompute_spring_metrics(v_point_id);
    END LOOP;

    FOR v_point_id IN
      SELECT DISTINCT point_id FROM public.spring_tea_reviews WHERE author_id = NEW.user_id
    LOOP
      PERFORM private.recompute_spring_tea_summary(v_point_id);
    END LOOP;
  END IF;

  RETURN NULL;
END;
$$;

REVOKE ALL ON FUNCTION private.sync_springs_on_moderation_change() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_moderation_flags_sync_springs
  AFTER INSERT OR UPDATE OF is_shadowbanned, is_banned ON public.user_moderation_flags
  FOR EACH ROW
  EXECUTE FUNCTION private.sync_springs_on_moderation_change();

-- 6. Spot Check-ins («Был здесь»)
-- Anti-stalking privacy: publicly expose ONLY checked_date (no minutes/seconds!).
CREATE TABLE public.spot_checkins (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  point_id UUID NOT NULL REFERENCES public.points(id) ON DELETE CASCADE,
  author_id UUID NOT NULL REFERENCES public.public_profiles(id) ON DELETE CASCADE,
  tea_name TEXT
    CONSTRAINT spot_checkins_tea_name_len CHECK (tea_name IS NULL OR char_length(btrim(tea_name)) BETWEEN 1 AND 120),
  notes TEXT
    CONSTRAINT spot_checkins_notes_len CHECK (notes IS NULL OR char_length(notes) <= 1000),
  photo_thumb_path TEXT
    CONSTRAINT spot_checkins_thumb_len CHECK (photo_thumb_path IS NULL OR char_length(photo_thumb_path) <= 500),
  photo_full_path TEXT
    CONSTRAINT spot_checkins_full_len CHECK (photo_full_path IS NULL OR char_length(photo_full_path) <= 500),
  checked_date DATE NOT NULL DEFAULT CURRENT_DATE,
  is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
  client_uuid UUID UNIQUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX spot_checkins_point_date_idx
  ON public.spot_checkins (point_id, checked_date DESC);

CREATE INDEX spot_checkins_author_date_idx
  ON public.spot_checkins (author_id, checked_date DESC);

-- SECURITY INVOKER guard on spot_checkins
CREATE OR REPLACE FUNCTION private.guard_spot_checkins_write()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, extensions
AS $$
BEGIN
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

      IF NOT private.is_current_user_moderator()
         AND private.current_user_trust_level() = 'newcomer'::public.trust_level
         AND (
           private.contains_link_or_obfuscation(NEW.tea_name)
           OR private.contains_link_or_obfuscation(NEW.notes)
         ) THEN
        RAISE EXCEPTION 'Newcomers cannot include links or handles in check-ins'
          USING ERRCODE = '42501';
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_spot_checkins_write() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_spot_checkins_guard_write
  BEFORE INSERT OR UPDATE ON public.spot_checkins
  FOR EACH ROW
  EXECUTE FUNCTION private.guard_spot_checkins_write();

-- Column-level SELECT revocation of created_at so exact check-in minutes can NEVER leak via Data API.
-- For convenient insert + returning in Flutter without RETURNING * 42501, use public.create_spot_checkin() RPC!
REVOKE ALL ON TABLE public.spot_checkins FROM PUBLIC, anon, authenticated;
GRANT SELECT (
  id,
  point_id,
  author_id,
  tea_name,
  notes,
  photo_thumb_path,
  photo_full_path,
  checked_date,
  is_deleted,
  client_uuid
) ON TABLE public.spot_checkins TO anon, authenticated;
GRANT INSERT (
  point_id,
  author_id,
  tea_name,
  notes,
  photo_thumb_path,
  photo_full_path,
  checked_date,
  client_uuid
) ON TABLE public.spot_checkins TO authenticated;
GRANT UPDATE (
  tea_name,
  notes,
  photo_thumb_path,
  photo_full_path,
  is_deleted
) ON TABLE public.spot_checkins TO authenticated;
GRANT ALL ON TABLE public.spot_checkins TO service_role;

-- Safe public view (WITH security_invoker = true!) for convenient select('*') in Flutter
CREATE VIEW public.spot_checkins_public
WITH (security_invoker = true) AS
SELECT
  id,
  point_id,
  author_id,
  tea_name,
  notes,
  photo_thumb_path,
  photo_full_path,
  checked_date
FROM public.spot_checkins
WHERE is_deleted = FALSE;

REVOKE ALL ON TABLE public.spot_checkins_public FROM PUBLIC;
GRANT SELECT ON TABLE public.spot_checkins_public TO anon, authenticated, service_role;
