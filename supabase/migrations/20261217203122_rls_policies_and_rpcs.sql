-- ============================================================================
-- Migration 07: Column-Level Least-Privilege Grants, Row Level Security (All 23
--               Tables) & Hardened RPC Functions
-- App: «Бананада» (от «Восьмой чаши»)
-- ============================================================================

SET search_path = public, extensions;

-- ============================================================================
-- SECTION 1: Explicit Column-Level Least-Privilege Grants (Defense-in-Depth)
-- Guarantees consistent exposure regardless of auto_expose_new_tables and blocks
-- client mutations of protected/immutable columns at the privilege layer itself.
-- ============================================================================

-- points: no direct client INSERT of editorial/partner/osm/counters; no UPDATE of immutable/server fields
REVOKE ALL ON TABLE public.points FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.points TO anon, authenticated;
GRANT INSERT (
  author_id,
  point_type,
  visibility,
  title,
  description,
  location,
  client_uuid
) ON TABLE public.points TO authenticated;
GRANT UPDATE (
  visibility,
  title,
  description,
  location,
  is_quarantined,
  is_deleted
) ON TABLE public.points TO authenticated;
GRANT ALL ON TABLE public.points TO service_role;

-- spot_details
REVOKE ALL ON TABLE public.spot_details FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.spot_details TO anon, authenticated;
GRANT INSERT (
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
) ON TABLE public.spot_details TO authenticated;
GRANT UPDATE (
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
) ON TABLE public.spot_details TO authenticated;
GRANT ALL ON TABLE public.spot_details TO service_role;

-- spring_details: server-maintained aggregates (latest_ppm/ph/measured_at, best_teas_summary) excluded
REVOKE ALL ON TABLE public.spring_details FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.spring_details TO anon, authenticated;
GRANT INSERT (
  point_id,
  ses_status,
  has_contamination_alert,
  alert_note
) ON TABLE public.spring_details TO authenticated;
GRANT UPDATE (
  ses_status,
  has_contamination_alert,
  alert_note
) ON TABLE public.spring_details TO authenticated;
GRANT ALL ON TABLE public.spring_details TO service_role;

-- spring_measurements: is_outlier excluded from INSERT (trigger-only); ppm & ph IMMUTABLE (excluded from UPDATE)
REVOKE ALL ON TABLE public.spring_measurements FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.spring_measurements TO anon, authenticated;
GRANT INSERT (
  point_id,
  author_id,
  ppm,
  ph,
  taste_tags,
  notes,
  client_uuid
) ON TABLE public.spring_measurements TO authenticated;
GRANT UPDATE (
  taste_tags,
  notes,
  is_outlier,
  is_deleted
) ON TABLE public.spring_measurements TO authenticated;
GRANT ALL ON TABLE public.spring_measurements TO service_role;

-- spring_tea_reviews
REVOKE ALL ON TABLE public.spring_tea_reviews FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.spring_tea_reviews TO anon, authenticated;
GRANT INSERT (
  point_id,
  author_id,
  tea_category,
  tea_name,
  rating,
  notes,
  client_uuid
) ON TABLE public.spring_tea_reviews TO authenticated;
GRANT UPDATE (
  tea_category,
  tea_name,
  rating,
  notes,
  is_deleted
) ON TABLE public.spring_tea_reviews TO authenticated;
GRANT ALL ON TABLE public.spring_tea_reviews TO service_role;

-- tea_caches: NO direct client INSERT (all 4 formats MUST go via create_tea_cache() RPC!);
-- display_location, radius_meters, cache_format, is_surprise excluded from UPDATE.
REVOKE ALL ON TABLE public.tea_caches FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.tea_caches TO anon, authenticated;
GRANT UPDATE (
  cache_mode,
  cache_status,
  public_content_desc,
  hint_text,
  shelf_venue_name,
  shelf_venue_address,
  shelf_hours,
  approved_by_moderator,
  approved_by,
  approved_at,
  last_verified_at,
  not_found_count
) ON TABLE public.tea_caches TO authenticated;
GRANT ALL ON TABLE public.tea_caches TO service_role;

-- Re-assert hard lockdown on sensitive internal tables
REVOKE ALL ON TABLE public.tea_cache_secrets FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.user_moderation_flags FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.auth_challenges FROM PUBLIC, anon, authenticated;

-- cache_finds: action_type immutable (excluded from UPDATE)
REVOKE ALL ON TABLE public.cache_finds FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.cache_finds TO anon, authenticated;
GRANT INSERT (
  cache_id,
  finder_id,
  action_type,
  note,
  photo_thumb_path,
  photo_full_path,
  client_uuid
) ON TABLE public.cache_finds TO authenticated;
GRANT UPDATE (
  note,
  photo_thumb_path,
  photo_full_path,
  is_deleted
) ON TABLE public.cache_finds TO authenticated;
GRANT ALL ON TABLE public.cache_finds TO service_role;

-- comments
REVOKE ALL ON TABLE public.comments FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.comments TO anon, authenticated;
GRANT INSERT (
  point_id,
  author_id,
  body,
  client_uuid
) ON TABLE public.comments TO authenticated;
GRANT UPDATE (
  body,
  is_quarantined,
  is_deleted
) ON TABLE public.comments TO authenticated;
GRANT ALL ON TABLE public.comments TO service_role;

-- point_photos
REVOKE ALL ON TABLE public.point_photos FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.point_photos TO anon, authenticated;
GRANT INSERT (
  point_id,
  author_id,
  thumb_path,
  full_path,
  sort_order
) ON TABLE public.point_photos TO authenticated;
GRANT UPDATE (
  sort_order,
  is_approved,
  is_deleted
) ON TABLE public.point_photos TO authenticated;
GRANT ALL ON TABLE public.point_photos TO service_role;

-- point_confirmations
REVOKE ALL ON TABLE public.point_confirmations FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.point_confirmations TO anon, authenticated;
GRANT INSERT (point_id, user_id) ON TABLE public.point_confirmations TO authenticated;
GRANT DELETE ON TABLE public.point_confirmations TO authenticated;
GRANT ALL ON TABLE public.point_confirmations TO service_role;

-- reports: guests never touch table directly (emergency reports go via report_suspicious_cache() RPC)
REVOKE ALL ON TABLE public.reports FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.reports TO authenticated;
GRANT INSERT (
  target_type,
  target_id,
  reporter_id,
  reason,
  details
) ON TABLE public.reports TO authenticated;
GRANT UPDATE (status) ON TABLE public.reports TO authenticated;
GRANT ALL ON TABLE public.reports TO service_role;

-- ============================================================================
-- SECTION 2: Additional Private RLS Helpers (Unexposed `private` Schema)
-- Core user/role helpers live in Migration 02; entitlement & point helpers here.
-- ============================================================================

CREATE OR REPLACE FUNCTION private.has_club_access()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
  SELECT
    private.is_current_user_moderator()
    OR EXISTS (
      SELECT 1
      FROM public.user_entitlements ue
      LEFT JOIN public.user_moderation_flags umf ON umf.user_id = ue.user_id
      WHERE ue.user_id = (SELECT auth.uid())
        AND COALESCE(umf.is_banned, FALSE) = FALSE
        AND (
          ue.can_access_club_spots = TRUE
          OR ue.tier IN ('club'::public.entitlement_tier, 'founder'::public.entitlement_tier)
        )
        AND (ue.expires_at IS NULL OR ue.expires_at > now())
    );
$$;

REVOKE ALL ON FUNCTION private.has_club_access() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.has_club_access() TO authenticated, service_role;

-- Approved public tea cache check (hides pending_moderation, rejected, emergency_hidden caches)
CREATE OR REPLACE FUNCTION private.is_cache_publicly_visible(p_point_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.tea_caches tc
    WHERE tc.point_id = p_point_id
      AND tc.approved_by_moderator = TRUE
      AND tc.cache_status IN (
        'active'::public.cache_status,
        'stale'::public.cache_status,
        'needs_check'::public.cache_status,
        'archived'::public.cache_status
      )
  );
$$;

REVOKE ALL ON FUNCTION private.is_cache_publicly_visible(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.is_cache_publicly_visible(UUID) TO anon, authenticated, service_role;

-- Check whether a cache is active and eligible for logging a find
CREATE OR REPLACE FUNCTION private.is_cache_findable(p_cache_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
  SELECT EXISTS (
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
      AND (
        p.visibility = 'public'::public.point_visibility
        OR (p.visibility = 'club_only'::public.point_visibility AND private.has_club_access())
      )
      AND private.is_author_publicly_visible(p.author_id)
  );
$$;

REVOKE ALL ON FUNCTION private.is_cache_findable(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_cache_findable(UUID) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION private.is_point_author(p_point_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.points p
    WHERE p.id = p_point_id
      AND p.author_id = (SELECT auth.uid())
      AND p.is_deleted = FALSE
  );
$$;

REVOKE ALL ON FUNCTION private.is_point_author(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_point_author(UUID) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION private.can_edit_point(p_point_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.points p
    WHERE p.id = p_point_id
      AND (
        (
          p.author_id = (SELECT auth.uid())
          AND p.is_deleted = FALSE
          AND NOT private.is_current_user_banned()
        )
        OR (
          p.visibility <> 'private'::public.point_visibility
          AND private.is_current_user_moderator()
        )
      )
  );
$$;

REVOKE ALL ON FUNCTION private.can_edit_point(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.can_edit_point(UUID) TO authenticated, service_role;

-- Centralized parent-point visibility check for all child tables & RPCs (prevents child-table IDOR)
CREATE OR REPLACE FUNCTION private.is_point_visible_to_caller(p_point_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.points p
    LEFT JOIN public.tea_caches tc ON tc.point_id = p.id
    WHERE p.id = p_point_id
      AND (
        -- Strictly owner-only personal spots (even keepers/admins cannot read other users' private spots)
        (
          p.visibility = 'private'::public.point_visibility
          AND p.author_id = (SELECT auth.uid())
          AND p.is_deleted = FALSE
        )
        OR (
          p.visibility <> 'private'::public.point_visibility
          AND (
            (
              (SELECT auth.uid()) IS NOT NULL
              AND private.is_current_user_moderator()
            )
            OR (
              p.author_id = (SELECT auth.uid())
              AND p.is_deleted = FALSE
            )
            OR (
              p.is_deleted = FALSE
              AND p.is_quarantined = FALSE
              AND (
                p.visibility = 'public'::public.point_visibility
                OR (
                  p.visibility = 'club_only'::public.point_visibility
                  AND (SELECT auth.uid()) IS NOT NULL
                  AND private.has_club_access()
                )
              )
              AND private.is_author_publicly_visible(p.author_id)
              AND (
                p.point_type <> 'cache'::public.point_type
                OR (
                  tc.point_id IS NOT NULL
                  AND tc.approved_by_moderator = TRUE
                  AND tc.cache_status IN (
                    'active'::public.cache_status,
                    'stale'::public.cache_status,
                    'needs_check'::public.cache_status,
                    'archived'::public.cache_status
                  )
                )
              )
            )
          )
        )
      )
  );
$$;

REVOKE ALL ON FUNCTION private.is_point_visible_to_caller(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.is_point_visible_to_caller(UUID) TO anon, authenticated, service_role;

-- Upgrade Migration 05's report target validator now that is_point_visible_to_caller() exists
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
  v_parent_point_id UUID;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF private.is_current_user_banned() THEN
    RAISE EXCEPTION 'Account is banned' USING ERRCODE = '42501';
  END IF;

  -- Resolve target and verify it exists, is not deleted, and its parent point is non-private & visible
  IF p_target_type = 'point'::public.report_target_type THEN
    SELECT p.id INTO v_parent_point_id
    FROM public.points p
    WHERE p.id = p_target_id
      AND p.is_deleted = FALSE
      AND p.visibility <> 'private'::public.point_visibility;
  ELSIF p_target_type = 'comment'::public.report_target_type THEN
    SELECT c.point_id INTO v_parent_point_id
    FROM public.comments c
    WHERE c.id = p_target_id AND c.is_deleted = FALSE;
  ELSIF p_target_type = 'photo'::public.report_target_type THEN
    SELECT ph.point_id INTO v_parent_point_id
    FROM public.point_photos ph
    WHERE ph.id = p_target_id AND ph.is_deleted = FALSE;
  ELSIF p_target_type = 'measurement'::public.report_target_type THEN
    SELECT sm.point_id INTO v_parent_point_id
    FROM public.spring_measurements sm
    WHERE sm.id = p_target_id AND sm.is_deleted = FALSE;
  ELSIF p_target_type = 'tea_review'::public.report_target_type THEN
    SELECT r.point_id INTO v_parent_point_id
    FROM public.spring_tea_reviews r
    WHERE r.id = p_target_id AND r.is_deleted = FALSE;
  ELSIF p_target_type = 'checkin'::public.report_target_type THEN
    SELECT sc.point_id INTO v_parent_point_id
    FROM public.spot_checkins sc
    WHERE sc.id = p_target_id AND sc.is_deleted = FALSE;
  ELSIF p_target_type = 'cache_find'::public.report_target_type THEN
    SELECT cf.cache_id INTO v_parent_point_id
    FROM public.cache_finds cf
    WHERE cf.id = p_target_id AND cf.is_deleted = FALSE;
  END IF;

  IF v_parent_point_id IS NULL
     OR NOT private.is_point_visible_to_caller(v_parent_point_id)
     OR EXISTS (
       SELECT 1 FROM public.points p
       WHERE p.id = v_parent_point_id
         AND p.visibility = 'private'::public.point_visibility
     ) THEN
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

-- ============================================================================
-- SECTION 3: Enable RLS on ALL 23 Tables & Define Explicit Policies
-- Rules enforced throughout:
--   - Explicit TO anon / TO authenticated clauses (no deprecated role helper, no user_metadata auth)
--   - (select auth.uid()) & (select private.xxx()) InitPlan caching
--   - BOTH USING and WITH CHECK on every UPDATE policy
-- ============================================================================

-- 1. public_profiles
ALTER TABLE public.public_profiles ENABLE ROW LEVEL SECURITY;

CREATE POLICY public_profiles_select_all
  ON public.public_profiles
  FOR SELECT
  TO anon, authenticated
  USING (TRUE);

CREATE POLICY public_profiles_update_own
  ON public.public_profiles
  FOR UPDATE
  TO authenticated
  USING (
    (SELECT auth.uid()) = id
    AND NOT (SELECT private.is_current_user_banned())
  )
  WITH CHECK (
    (SELECT auth.uid()) = id
  );

-- 2. private_accounts
ALTER TABLE public.private_accounts ENABLE ROW LEVEL SECURITY;

CREATE POLICY private_accounts_select_own
  ON public.private_accounts
  FOR SELECT
  TO authenticated
  USING ((SELECT auth.uid()) = id);

CREATE POLICY private_accounts_update_own
  ON public.private_accounts
  FOR UPDATE
  TO authenticated
  USING ((SELECT auth.uid()) = id)
  WITH CHECK ((SELECT auth.uid()) = id);

-- 3. user_moderation_flags (LOCKED: RLS enabled, ZERO client policies, REVOKE ALL)
ALTER TABLE public.user_moderation_flags ENABLE ROW LEVEL SECURITY;

-- 4. points
ALTER TABLE public.points ENABLE ROW LEVEL SECURITY;

CREATE POLICY points_select_anon
  ON public.points
  FOR SELECT
  TO anon
  USING (
    visibility = 'public'::public.point_visibility
    AND is_deleted = FALSE
    AND is_quarantined = FALSE
    AND private.is_author_publicly_visible(author_id)
    AND (
      point_type <> 'cache'::public.point_type
      OR private.is_cache_publicly_visible(id)
    )
  );

CREATE POLICY points_select_authenticated
  ON public.points
  FOR SELECT
  TO authenticated
  USING (
    (
      visibility = 'private'::public.point_visibility
      AND author_id = (SELECT auth.uid())
      AND is_deleted = FALSE
    )
    OR (
      visibility <> 'private'::public.point_visibility
      AND (
        (SELECT private.is_current_user_moderator())
        OR (author_id = (SELECT auth.uid()) AND is_deleted = FALSE)
        OR (
          is_deleted = FALSE
          AND is_quarantined = FALSE
          AND (
            visibility = 'public'::public.point_visibility
            OR (
              visibility = 'club_only'::public.point_visibility
              AND (SELECT private.has_club_access())
            )
          )
          AND private.is_author_publicly_visible(author_id)
          AND (
            point_type <> 'cache'::public.point_type
            OR private.is_cache_publicly_visible(id)
          )
        )
      )
    )
  );

-- Direct INSERT forbids point_type = 'cache' (must use create_tea_cache() RPC),
-- forbids friends_only in v1, and gates club_only to trusted+ with club access.
CREATE POLICY points_insert_authenticated
  ON public.points
  FOR INSERT
  TO authenticated
  WITH CHECK (
    author_id = (SELECT auth.uid())
    AND NOT (SELECT private.is_current_user_banned())
    AND point_type <> 'cache'::public.point_type
    AND visibility <> 'friends_only'::public.point_visibility
    AND (
      visibility <> 'club_only'::public.point_visibility
      OR (
        (SELECT private.is_current_user_trusted_or_above())
        AND (SELECT private.has_club_access())
      )
    )
    AND editorial_status = 'none'::public.editorial_status
    AND is_partner = FALSE
    AND partner_tier = 'none'::public.partner_tier
    AND osm_id IS NULL
    AND confirmations_count = 0
    AND is_quarantined = FALSE
    AND is_deleted = FALSE
    AND (
      point_type <> 'teahouse'::public.point_type
      OR (SELECT private.is_current_user_admin())
    )
  );

CREATE POLICY points_update_own
  ON public.points
  FOR UPDATE
  TO authenticated
  USING (
    author_id = (SELECT auth.uid())
    AND is_deleted = FALSE
    AND NOT (SELECT private.is_current_user_banned())
  )
  WITH CHECK (
    author_id = (SELECT auth.uid())
    AND visibility <> 'friends_only'::public.point_visibility
    AND (
      visibility <> 'club_only'::public.point_visibility
      OR (
        (SELECT private.is_current_user_trusted_or_above())
        AND (SELECT private.has_club_access())
      )
    )
  );

CREATE POLICY points_update_moderator
  ON public.points
  FOR UPDATE
  TO authenticated
  USING (
    visibility <> 'private'::public.point_visibility
    AND (SELECT private.is_current_user_moderator())
  )
  WITH CHECK (
    visibility <> 'private'::public.point_visibility
    AND (SELECT private.is_current_user_moderator())
  );

-- 5. spot_details (can_edit_point allows both author and moderators to attach details)
ALTER TABLE public.spot_details ENABLE ROW LEVEL SECURITY;

CREATE POLICY spot_details_select_visible
  ON public.spot_details
  FOR SELECT
  TO anon, authenticated
  USING (private.is_point_visible_to_caller(point_id));

CREATE POLICY spot_details_insert_editor
  ON public.spot_details
  FOR INSERT
  TO authenticated
  WITH CHECK (
    private.can_edit_point(point_id)
    AND NOT (SELECT private.is_current_user_banned())
  );

CREATE POLICY spot_details_update_editor
  ON public.spot_details
  FOR UPDATE
  TO authenticated
  USING (private.can_edit_point(point_id))
  WITH CHECK (private.can_edit_point(point_id));

-- 6. spring_details (can_edit_point allows moderators to add details to OSM springs!)
ALTER TABLE public.spring_details ENABLE ROW LEVEL SECURITY;

CREATE POLICY spring_details_select_visible
  ON public.spring_details
  FOR SELECT
  TO anon, authenticated
  USING (private.is_point_visible_to_caller(point_id));

CREATE POLICY spring_details_insert_editor
  ON public.spring_details
  FOR INSERT
  TO authenticated
  WITH CHECK (
    private.can_edit_point(point_id)
    AND NOT (SELECT private.is_current_user_banned())
  );

CREATE POLICY spring_details_update_editor
  ON public.spring_details
  FOR UPDATE
  TO authenticated
  USING (private.can_edit_point(point_id))
  WITH CHECK (private.can_edit_point(point_id));

-- 7. spring_measurements (is_outlier is controlled solely by BEFORE INSERT trigger, never client)
ALTER TABLE public.spring_measurements ENABLE ROW LEVEL SECURITY;

CREATE POLICY spring_measurements_select_anon
  ON public.spring_measurements
  FOR SELECT
  TO anon
  USING (
    is_deleted = FALSE
    AND private.is_point_visible_to_caller(point_id)
    AND private.is_author_publicly_visible(author_id)
  );

CREATE POLICY spring_measurements_select_authenticated
  ON public.spring_measurements
  FOR SELECT
  TO authenticated
  USING (
    private.is_point_visible_to_caller(point_id)
    AND (
      (SELECT private.is_current_user_moderator())
      OR (
        is_deleted = FALSE
        AND private.is_author_publicly_visible(author_id)
      )
    )
  );

CREATE POLICY spring_measurements_insert_authenticated
  ON public.spring_measurements
  FOR INSERT
  TO authenticated
  WITH CHECK (
    author_id = (SELECT auth.uid())
    AND NOT (SELECT private.is_current_user_banned())
    AND is_deleted = FALSE
    AND private.is_point_visible_to_caller(point_id)
  );

CREATE POLICY spring_measurements_update_own
  ON public.spring_measurements
  FOR UPDATE
  TO authenticated
  USING (
    author_id = (SELECT auth.uid())
    AND is_deleted = FALSE
    AND NOT (SELECT private.is_current_user_banned())
  )
  WITH CHECK (
    author_id = (SELECT auth.uid())
  );

CREATE POLICY spring_measurements_update_moderator
  ON public.spring_measurements
  FOR UPDATE
  TO authenticated
  USING ((SELECT private.is_current_user_moderator()))
  WITH CHECK ((SELECT private.is_current_user_moderator()));

-- 8. spring_tea_reviews
ALTER TABLE public.spring_tea_reviews ENABLE ROW LEVEL SECURITY;

CREATE POLICY spring_tea_reviews_select_anon
  ON public.spring_tea_reviews
  FOR SELECT
  TO anon
  USING (
    is_deleted = FALSE
    AND private.is_point_visible_to_caller(point_id)
    AND private.is_author_publicly_visible(author_id)
  );

CREATE POLICY spring_tea_reviews_select_authenticated
  ON public.spring_tea_reviews
  FOR SELECT
  TO authenticated
  USING (
    private.is_point_visible_to_caller(point_id)
    AND (
      (SELECT private.is_current_user_moderator())
      OR (
        is_deleted = FALSE
        AND private.is_author_publicly_visible(author_id)
      )
    )
  );

CREATE POLICY spring_tea_reviews_insert_authenticated
  ON public.spring_tea_reviews
  FOR INSERT
  TO authenticated
  WITH CHECK (
    author_id = (SELECT auth.uid())
    AND NOT (SELECT private.is_current_user_banned())
    AND is_deleted = FALSE
    AND private.is_point_visible_to_caller(point_id)
  );

CREATE POLICY spring_tea_reviews_update_own
  ON public.spring_tea_reviews
  FOR UPDATE
  TO authenticated
  USING (
    author_id = (SELECT auth.uid())
    AND is_deleted = FALSE
    AND NOT (SELECT private.is_current_user_banned())
  )
  WITH CHECK (
    author_id = (SELECT auth.uid())
  );

CREATE POLICY spring_tea_reviews_update_moderator
  ON public.spring_tea_reviews
  FOR UPDATE
  TO authenticated
  USING ((SELECT private.is_current_user_moderator()))
  WITH CHECK ((SELECT private.is_current_user_moderator()));

-- 9. spot_checkins (created_at column already revoked from anon & authenticated)
ALTER TABLE public.spot_checkins ENABLE ROW LEVEL SECURITY;

CREATE POLICY spot_checkins_select_anon
  ON public.spot_checkins
  FOR SELECT
  TO anon
  USING (
    is_deleted = FALSE
    AND private.is_point_visible_to_caller(point_id)
    AND private.is_author_publicly_visible(author_id)
  );

CREATE POLICY spot_checkins_select_authenticated
  ON public.spot_checkins
  FOR SELECT
  TO authenticated
  USING (
    private.is_point_visible_to_caller(point_id)
    AND (
      (SELECT private.is_current_user_moderator())
      OR (
        is_deleted = FALSE
        AND private.is_author_publicly_visible(author_id)
      )
    )
  );

CREATE POLICY spot_checkins_insert_authenticated
  ON public.spot_checkins
  FOR INSERT
  TO authenticated
  WITH CHECK (
    author_id = (SELECT auth.uid())
    AND NOT (SELECT private.is_current_user_banned())
    AND is_deleted = FALSE
    AND private.is_point_visible_to_caller(point_id)
  );

CREATE POLICY spot_checkins_update_own
  ON public.spot_checkins
  FOR UPDATE
  TO authenticated
  USING (
    author_id = (SELECT auth.uid())
    AND is_deleted = FALSE
    AND NOT (SELECT private.is_current_user_banned())
  )
  WITH CHECK (
    author_id = (SELECT auth.uid())
  );

CREATE POLICY spot_checkins_update_moderator
  ON public.spot_checkins
  FOR UPDATE
  TO authenticated
  USING ((SELECT private.is_current_user_moderator()))
  WITH CHECK ((SELECT private.is_current_user_moderator()));

-- 10. tea_caches (NO client INSERT policy — creation exclusively via create_tea_cache() RPC)
ALTER TABLE public.tea_caches ENABLE ROW LEVEL SECURITY;

CREATE POLICY tea_caches_select_anon
  ON public.tea_caches
  FOR SELECT
  TO anon
  USING (
    approved_by_moderator = TRUE
    AND cache_status IN (
      'active'::public.cache_status,
      'stale'::public.cache_status,
      'needs_check'::public.cache_status,
      'archived'::public.cache_status
    )
    AND private.is_point_visible_to_caller(point_id)
  );

CREATE POLICY tea_caches_select_authenticated
  ON public.tea_caches
  FOR SELECT
  TO authenticated
  USING (
    private.is_point_visible_to_caller(point_id)
    AND (
      (SELECT private.is_current_user_moderator())
      OR private.is_point_author(point_id)
      OR (
        approved_by_moderator = TRUE
        AND cache_status IN (
          'active'::public.cache_status,
          'stale'::public.cache_status,
          'needs_check'::public.cache_status,
          'archived'::public.cache_status
        )
      )
    )
  );

CREATE POLICY tea_caches_update_author
  ON public.tea_caches
  FOR UPDATE
  TO authenticated
  USING (
    private.is_point_author(point_id)
    AND NOT (SELECT private.is_current_user_banned())
  )
  WITH CHECK (
    private.is_point_author(point_id)
  );

CREATE POLICY tea_caches_update_moderator
  ON public.tea_caches
  FOR UPDATE
  TO authenticated
  USING ((SELECT private.is_current_user_moderator()))
  WITH CHECK ((SELECT private.is_current_user_moderator()));

-- 11. tea_cache_secrets (LOCKED: RLS enabled, ZERO client policies, REVOKE ALL)
ALTER TABLE public.tea_cache_secrets ENABLE ROW LEVEL SECURITY;

-- 12. cache_finds
ALTER TABLE public.cache_finds ENABLE ROW LEVEL SECURITY;

CREATE POLICY cache_finds_select_anon
  ON public.cache_finds
  FOR SELECT
  TO anon
  USING (
    is_deleted = FALSE
    AND private.is_point_visible_to_caller(cache_id)
    AND private.is_author_publicly_visible(finder_id)
  );

CREATE POLICY cache_finds_select_authenticated
  ON public.cache_finds
  FOR SELECT
  TO authenticated
  USING (
    private.is_point_visible_to_caller(cache_id)
    AND (
      (SELECT private.is_current_user_moderator())
      OR (
        is_deleted = FALSE
        AND private.is_author_publicly_visible(finder_id)
      )
    )
  );

CREATE POLICY cache_finds_insert_authenticated
  ON public.cache_finds
  FOR INSERT
  TO authenticated
  WITH CHECK (
    finder_id = (SELECT auth.uid())
    AND NOT (SELECT private.is_current_user_banned())
    AND is_deleted = FALSE
    AND private.is_cache_findable(cache_id)
  );

CREATE POLICY cache_finds_update_own
  ON public.cache_finds
  FOR UPDATE
  TO authenticated
  USING (
    finder_id = (SELECT auth.uid())
    AND is_deleted = FALSE
    AND NOT (SELECT private.is_current_user_banned())
  )
  WITH CHECK (
    finder_id = (SELECT auth.uid())
  );

CREATE POLICY cache_finds_update_moderator
  ON public.cache_finds
  FOR UPDATE
  TO authenticated
  USING ((SELECT private.is_current_user_moderator()))
  WITH CHECK ((SELECT private.is_current_user_moderator()));

-- 13. comments
ALTER TABLE public.comments ENABLE ROW LEVEL SECURITY;

CREATE POLICY comments_select_anon
  ON public.comments
  FOR SELECT
  TO anon
  USING (
    is_deleted = FALSE
    AND is_quarantined = FALSE
    AND private.is_point_visible_to_caller(point_id)
    AND private.is_author_publicly_visible(author_id)
  );

CREATE POLICY comments_select_authenticated
  ON public.comments
  FOR SELECT
  TO authenticated
  USING (
    private.is_point_visible_to_caller(point_id)
    AND (
      (SELECT private.is_current_user_moderator())
      OR (author_id = (SELECT auth.uid()) AND is_deleted = FALSE)
      OR (
        is_deleted = FALSE
        AND is_quarantined = FALSE
        AND private.is_author_publicly_visible(author_id)
      )
    )
  );

CREATE POLICY comments_insert_authenticated
  ON public.comments
  FOR INSERT
  TO authenticated
  WITH CHECK (
    author_id = (SELECT auth.uid())
    AND NOT (SELECT private.is_current_user_banned())
    AND is_quarantined = FALSE
    AND is_deleted = FALSE
    AND private.is_point_visible_to_caller(point_id)
  );

CREATE POLICY comments_update_own
  ON public.comments
  FOR UPDATE
  TO authenticated
  USING (
    author_id = (SELECT auth.uid())
    AND is_deleted = FALSE
    AND NOT (SELECT private.is_current_user_banned())
  )
  WITH CHECK (
    author_id = (SELECT auth.uid())
  );

CREATE POLICY comments_update_moderator
  ON public.comments
  FOR UPDATE
  TO authenticated
  USING ((SELECT private.is_current_user_moderator()))
  WITH CHECK ((SELECT private.is_current_user_moderator()));

-- 14. point_photos
ALTER TABLE public.point_photos ENABLE ROW LEVEL SECURITY;

CREATE POLICY point_photos_select_anon
  ON public.point_photos
  FOR SELECT
  TO anon
  USING (
    is_approved = TRUE
    AND is_deleted = FALSE
    AND private.is_point_visible_to_caller(point_id)
    AND private.is_author_publicly_visible(author_id)
  );

CREATE POLICY point_photos_select_authenticated
  ON public.point_photos
  FOR SELECT
  TO authenticated
  USING (
    private.is_point_visible_to_caller(point_id)
    AND (
      (SELECT private.is_current_user_moderator())
      OR (author_id = (SELECT auth.uid()) AND is_deleted = FALSE)
      OR (
        is_approved = TRUE
        AND is_deleted = FALSE
        AND private.is_author_publicly_visible(author_id)
      )
    )
  );

CREATE POLICY point_photos_insert_authenticated
  ON public.point_photos
  FOR INSERT
  TO authenticated
  WITH CHECK (
    author_id = (SELECT auth.uid())
    AND NOT (SELECT private.is_current_user_banned())
    AND is_deleted = FALSE
    AND private.is_point_visible_to_caller(point_id)
  );

CREATE POLICY point_photos_update_own
  ON public.point_photos
  FOR UPDATE
  TO authenticated
  USING (
    author_id = (SELECT auth.uid())
    AND is_deleted = FALSE
    AND NOT (SELECT private.is_current_user_banned())
  )
  WITH CHECK (
    author_id = (SELECT auth.uid())
  );

CREATE POLICY point_photos_update_moderator
  ON public.point_photos
  FOR UPDATE
  TO authenticated
  USING ((SELECT private.is_current_user_moderator()))
  WITH CHECK ((SELECT private.is_current_user_moderator()));

-- 15. point_confirmations
ALTER TABLE public.point_confirmations ENABLE ROW LEVEL SECURITY;

CREATE POLICY point_confirmations_select_visible
  ON public.point_confirmations
  FOR SELECT
  TO anon, authenticated
  USING (
    private.is_point_visible_to_caller(point_id)
    AND private.is_author_publicly_visible(user_id)
  );

CREATE POLICY point_confirmations_insert_authenticated
  ON public.point_confirmations
  FOR INSERT
  TO authenticated
  WITH CHECK (
    user_id = (SELECT auth.uid())
    AND NOT (SELECT private.is_current_user_banned())
    AND private.is_point_visible_to_caller(point_id)
  );

CREATE POLICY point_confirmations_delete_own
  ON public.point_confirmations
  FOR DELETE
  TO authenticated
  USING (
    user_id = (SELECT auth.uid())
    AND NOT (SELECT private.is_current_user_banned())
  );

-- 16. reports
ALTER TABLE public.reports ENABLE ROW LEVEL SECURITY;

CREATE POLICY reports_select_own_or_moderator
  ON public.reports
  FOR SELECT
  TO authenticated
  USING (
    reporter_id = (SELECT auth.uid())
    OR (SELECT private.is_current_user_moderator())
  );

CREATE POLICY reports_insert_authenticated
  ON public.reports
  FOR INSERT
  TO authenticated
  WITH CHECK (
    reporter_id = (SELECT auth.uid())
    AND NOT (SELECT private.is_current_user_banned())
    AND is_emergency_suspicious = FALSE
    AND status = 'open'::public.report_status
    AND resolved_by IS NULL
    AND resolved_at IS NULL
  );

CREATE POLICY reports_update_moderator
  ON public.reports
  FOR UPDATE
  TO authenticated
  USING ((SELECT private.is_current_user_moderator()))
  WITH CHECK ((SELECT private.is_current_user_moderator()));

-- 17. media_uploads (read-only for owner/moderator; writes strictly via server pipeline)
ALTER TABLE public.media_uploads ENABLE ROW LEVEL SECURITY;

CREATE POLICY media_uploads_select_own_or_moderator
  ON public.media_uploads
  FOR SELECT
  TO authenticated
  USING (
    user_id = (SELECT auth.uid())
    OR (SELECT private.is_current_user_moderator())
  );

-- 18. auth_challenges (LOCKED: RLS enabled, ZERO client policies, REVOKE ALL)
ALTER TABLE public.auth_challenges ENABLE ROW LEVEL SECURITY;

-- 19. app_config
ALTER TABLE public.app_config ENABLE ROW LEVEL SECURITY;

CREATE POLICY app_config_select_all
  ON public.app_config
  FOR SELECT
  TO anon, authenticated
  USING (TRUE);

CREATE POLICY app_config_update_admin
  ON public.app_config
  FOR UPDATE
  TO authenticated
  USING ((SELECT private.is_current_user_admin()))
  WITH CHECK (
    (SELECT private.is_current_user_admin())
    AND id = 1
  );

-- 20. subscriptions
ALTER TABLE public.subscriptions ENABLE ROW LEVEL SECURITY;

CREATE POLICY subscriptions_select_own_or_admin
  ON public.subscriptions
  FOR SELECT
  TO authenticated
  USING (
    user_id = (SELECT auth.uid())
    OR (SELECT private.is_current_user_admin())
  );

-- 21. user_entitlements
ALTER TABLE public.user_entitlements ENABLE ROW LEVEL SECURITY;

CREATE POLICY user_entitlements_select_own_or_admin
  ON public.user_entitlements
  FOR SELECT
  TO authenticated
  USING (
    user_id = (SELECT auth.uid())
    OR (SELECT private.is_current_user_admin())
  );

-- 22. partners (split into separate anon & authenticated policies so anon never calls admin helper!)
ALTER TABLE public.partners ENABLE ROW LEVEL SECURITY;

CREATE POLICY partners_select_anon
  ON public.partners
  FOR SELECT
  TO anon
  USING (is_active = TRUE);

CREATE POLICY partners_select_authenticated
  ON public.partners
  FOR SELECT
  TO authenticated
  USING (
    is_active = TRUE
    OR (SELECT private.is_current_user_admin())
  );

CREATE POLICY partners_insert_admin
  ON public.partners
  FOR INSERT
  TO authenticated
  WITH CHECK ((SELECT private.is_current_user_admin()));

CREATE POLICY partners_update_admin
  ON public.partners
  FOR UPDATE
  TO authenticated
  USING ((SELECT private.is_current_user_admin()))
  WITH CHECK ((SELECT private.is_current_user_admin()));

-- 23. partner_redemptions
ALTER TABLE public.partner_redemptions ENABLE ROW LEVEL SECURITY;

CREATE POLICY partner_redemptions_select_own_or_admin
  ON public.partner_redemptions
  FOR SELECT
  TO authenticated
  USING (
    user_id = (SELECT auth.uid())
    OR (SELECT private.is_current_user_admin())
  );

-- ============================================================================
-- SECTION 4: Public RPC Functions (Hardened search_path & Explicit Grants)
-- ============================================================================

-- 4.1 High-Performance Viewport Map Query (Controlled SECURITY DEFINER)
-- Evaluates caller identity, moderator & club entitlements ONCE, and performs a
-- single LEFT JOIN to user_moderation_flags — eliminating N*4 per-row RLS helper
-- overhead across 30,000+ OSM springs while preserving exact visibility invariants!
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
    LIMIT 1000;
  ELSE
    -- Antimeridian-crossing viewport (e.g. Russian Far East / Chukotka)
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
    LIMIT 1000;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.get_map_points(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, public.point_type, BOOLEAN, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_map_points(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, public.point_type, BOOLEAN, BOOLEAN) TO anon, authenticated, service_role;

-- 4.2 Strict 25m Nearby Duplicate Check
-- SECURITY INVARIANT:
--   - Checks ONLY active public 'spot' or 'spring' points of the SAME category.
--   - NEVER touches 'cache', 'teahouse', or any private/club_only/friends_only points!
CREATE OR REPLACE FUNCTION public.check_nearby_duplicate(
  p_lng DOUBLE PRECISION,
  p_lat DOUBLE PRECISION,
  p_type public.point_type
)
RETURNS TABLE (
  id UUID,
  title TEXT,
  point_type public.point_type,
  editorial_status public.editorial_status,
  distance_meters DOUBLE PRECISION
)
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_geog geography(Point, 4326);
BEGIN
  -- NaN-safe coordinate validation
  IF p_lng IS NULL OR p_lat IS NULL
     OR NOT (p_lng BETWEEN -180.0 AND 180.0)
     OR NOT (p_lat BETWEEN -90.0 AND 90.0) THEN
    RAISE EXCEPTION 'Invalid coordinates' USING ERRCODE = '22023';
  END IF;

  -- Hard category boundary: NEVER probe caches or teahouses
  IF p_type IS NULL OR p_type NOT IN ('spot'::public.point_type, 'spring'::public.point_type) THEN
    RETURN;
  END IF;

  v_geog := ST_SetSRID(ST_MakePoint(p_lng, p_lat), 4326)::geography;

  RETURN QUERY
  SELECT
    p.id,
    p.title,
    p.point_type,
    p.editorial_status,
    ROUND(ST_Distance(p.location, v_geog)::numeric, 1)::DOUBLE PRECISION AS distance_meters
  FROM public.points p
  WHERE p.point_type = p_type
    AND p.point_type IN ('spot'::public.point_type, 'spring'::public.point_type)
    AND p.visibility = 'public'::public.point_visibility
    AND p.is_deleted = FALSE
    AND p.is_quarantined = FALSE
    AND ST_DWithin(p.location, v_geog, 25.0)
  ORDER BY ST_Distance(p.location, v_geog) ASC
  LIMIT 5;
END;
$$;

REVOKE ALL ON FUNCTION public.check_nearby_duplicate(DOUBLE PRECISION, DOUBLE PRECISION, public.point_type) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.check_nearby_duplicate(DOUBLE PRECISION, DOUBLE PRECISION, public.point_type) TO authenticated, service_role;

-- 4.3 Emergency Suspicious Cache Report (Guests & Users with Hardened Anti-Spam)
CREATE OR REPLACE FUNCTION public.report_suspicious_cache(
  p_cache_id UUID,
  p_details TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_caller UUID := (SELECT auth.uid());
  v_caller_trust public.trust_level := NULL;
  v_caller_banned BOOLEAN := FALSE;
  v_caller_shadowbanned BOOLEAN := FALSE;
  v_headers JSONB := '{}'::jsonb;
  v_xff TEXT;
  v_xff_parts TEXT[];
  v_xff_last TEXT;
  v_ip TEXT;
  v_fingerprint TEXT;
  v_client_daily_limit INT := 1;
  v_recent_fp_count BIGINT := 0;
  v_recent_low_trust_global BIGINT := 0;
  v_report_id UUID;
  v_clean_details TEXT;
  v_cache_ok BOOLEAN := FALSE;
BEGIN
  IF p_cache_id IS NULL THEN
    RAISE EXCEPTION 'p_cache_id is required' USING ERRCODE = '22023';
  END IF;

  -- Check authenticated caller's ban/shadowban/trust status FIRST
  IF v_caller IS NOT NULL THEN
    SELECT COALESCE(is_banned, FALSE), COALESCE(is_shadowbanned, FALSE)
    INTO v_caller_banned, v_caller_shadowbanned
    FROM public.user_moderation_flags
    WHERE user_id = v_caller;

    IF COALESCE(v_caller_banned, FALSE) THEN
      RAISE EXCEPTION 'Account is banned' USING ERRCODE = '42501';
    END IF;

    SELECT trust_level INTO v_caller_trust
    FROM public.public_profiles
    WHERE id = v_caller;
  END IF;

  -- Verify cache is active, non-quarantined, approved, AND actually visible to caller
  -- (prevents guests from probing or hiding club_only / pending / hidden caches!)
  SELECT EXISTS (
    SELECT 1
    FROM public.tea_caches tc
    JOIN public.points p ON p.id = tc.point_id
    WHERE tc.point_id = p_cache_id
      AND p.is_deleted = FALSE
      AND p.is_quarantined = FALSE
      AND tc.approved_by_moderator = TRUE
      AND tc.cache_status IN (
        'active'::public.cache_status,
        'stale'::public.cache_status,
        'needs_check'::public.cache_status
      )
      AND private.is_point_visible_to_caller(p_cache_id)
  ) INTO v_cache_ok;

  IF NOT v_cache_ok THEN
    RETURN jsonb_build_object(
      'ok', FALSE,
      'reason', 'cache_not_active_or_not_found'
    );
  END IF;

  -- Build privacy-preserving caller fingerprint
  IF v_caller IS NOT NULL THEN
    v_fingerprint := 'uid:' || v_caller::text;
    v_client_daily_limit := CASE
      WHEN v_caller_trust >= 'trusted'::public.trust_level THEN 3
      ELSE 1
    END;
  ELSE
    BEGIN
      v_headers := COALESCE(NULLIF(current_setting('request.headers', true), '')::jsonb, '{}'::jsonb);
    EXCEPTION WHEN OTHERS THEN
      v_headers := '{}'::jsonb;
    END;

    -- Use RIGHTMOST (proxy-appended) IP from X-Forwarded-For to prevent client header spoofing
    v_xff := NULLIF(btrim(COALESCE(v_headers ->> 'x-forwarded-for', '')), '');
    IF v_xff IS NOT NULL THEN
      v_xff_parts := string_to_array(v_xff, ',');
      v_xff_last := NULLIF(btrim(v_xff_parts[array_upper(v_xff_parts, 1)]), '');
    END IF;

    v_ip := COALESCE(
      NULLIF(btrim(v_headers ->> 'cf-connecting-ip'), ''),
      v_xff_last,
      NULLIF(btrim(v_headers ->> 'x-real-ip'), ''),
      'anon_unknown'
    );
    v_fingerprint := 'ip:' || encode(digest('bananada_emergency:' || v_ip, 'sha256'), 'hex');
    v_client_daily_limit := 1;
  END IF;

  -- Serialize per-fingerprint emergency reports to block burst race attacks
  PERFORM pg_advisory_xact_lock(hashtext('emergency_report:' || v_fingerprint));

  -- Deduplicate repeat clicks from same client on the same cache
  IF EXISTS (
    SELECT 1
    FROM public.reports
    WHERE target_type = 'point'::public.report_target_type
      AND target_id = p_cache_id
      AND reporter_fingerprint = v_fingerprint
      AND is_emergency_suspicious = TRUE
      AND status = 'open'::public.report_status
  ) THEN
    RETURN jsonb_build_object(
      'ok', TRUE,
      'cache_id', p_cache_id,
      'already_reported', TRUE,
      'hidden', TRUE
    );
  END IF;

  -- Per-client anti-spam limit: anon/newcomer max 1/24h, trusted+ max 3/24h
  SELECT COUNT(*)
  INTO v_recent_fp_count
  FROM public.reports
  WHERE reporter_fingerprint = v_fingerprint
    AND is_emergency_suspicious = TRUE
    AND created_at >= now() - interval '24 hours';

  IF v_recent_fp_count >= v_client_daily_limit THEN
    RAISE EXCEPTION 'Emergency report rate limit reached; please try again later'
      USING ERRCODE = 'P0001';
  END IF;

  -- Unified global circuit breaker across anon + newcomer (weight = 0.00): max 10/hour
  IF v_caller IS NULL OR v_caller_trust = 'newcomer'::public.trust_level THEN
    PERFORM pg_advisory_xact_lock(hashtext('emergency_report_low_trust_global'));

    SELECT COUNT(*)
    INTO v_recent_low_trust_global
    FROM public.reports
    WHERE is_emergency_suspicious = TRUE
      AND weight = 0.00
      AND created_at >= now() - interval '1 hour';

    IF v_recent_low_trust_global >= 10 THEN
      RAISE EXCEPTION 'Emergency report circuit breaker active; please contact moderation directly'
        USING ERRCODE = 'P0001';
    END IF;
  END IF;

  v_clean_details := NULLIF(left(btrim(COALESCE(p_details, '')), 1000), '');

  -- Insert fires trg_reports_auto_quarantine, which immediately hides the cache
  -- UNLESS caller is shadowbanned (silent no-op).
  INSERT INTO public.reports (
    target_type,
    target_id,
    reporter_id,
    reporter_fingerprint,
    reason,
    details,
    is_emergency_suspicious
  )
  VALUES (
    'point'::public.report_target_type,
    p_cache_id,
    v_caller,
    v_fingerprint,
    'emergency_suspicious_cache',
    v_clean_details,
    TRUE
  )
  RETURNING id INTO v_report_id;

  -- ALWAYS return hidden = TRUE so shadowbanned users cannot detect their shadowban!
  RETURN jsonb_build_object(
    'ok', TRUE,
    'cache_id', p_cache_id,
    'report_id', v_report_id,
    'hidden', TRUE
  );
END;
$$;

REVOKE ALL ON FUNCTION public.report_suspicious_cache(UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.report_suspicious_cache(UUID, TEXT) TO anon, authenticated, service_role;

-- 4.4 Exclusive «Проверено Восьмой чашей» Editorial Badge Toggle (Admin ONLY)
CREATE OR REPLACE FUNCTION public.toggle_8cha_verified(
  p_point_id UUID,
  p_verified BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_caller UUID := (SELECT auth.uid());
  v_point RECORD;
  v_new_status public.editorial_status;
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF NOT private.is_current_user_admin() THEN
    RAISE EXCEPTION 'Forbidden: only admin can toggle verified_by_8cha status' USING ERRCODE = '42501';
  END IF;

  IF p_point_id IS NULL OR p_verified IS NULL THEN
    RAISE EXCEPTION 'p_point_id and p_verified are required' USING ERRCODE = '22023';
  END IF;

  SELECT id, visibility, is_deleted
  INTO v_point
  FROM public.points
  WHERE id = p_point_id
  FOR UPDATE;

  IF NOT FOUND OR v_point.is_deleted = TRUE THEN
    RAISE EXCEPTION 'Point not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_point.visibility = 'private'::public.point_visibility THEN
    RAISE EXCEPTION 'Cannot assign editorial badge to a private point' USING ERRCODE = '23514';
  END IF;

  v_new_status := CASE
    WHEN p_verified THEN 'verified_by_8cha'::public.editorial_status
    ELSE 'none'::public.editorial_status
  END;

  UPDATE public.points
  SET editorial_status = v_new_status,
      is_quarantined = CASE WHEN p_verified THEN FALSE ELSE is_quarantined END,
      updated_at = now()
  WHERE id = p_point_id;

  RETURN jsonb_build_object(
    'ok', TRUE,
    'point_id', p_point_id,
    'editorial_status', v_new_status
  );
END;
$$;

REVOKE ALL ON FUNCTION public.toggle_8cha_verified(UUID, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.toggle_8cha_verified(UUID, BOOLEAN) TO authenticated, service_role;

-- 4.5 Promote / Manage User Trust Level
--   - admin: can assign newcomer / trusted / keeper to any non-admin target
--     (admin elevation itself is intentionally restricted to SQL / service_role)
--   - keeper: can ONLY promote newcomer -> trusted
CREATE OR REPLACE FUNCTION public.promote_user_trust(
  p_target_user_id UUID,
  p_new_level public.trust_level
)
RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_caller UUID := (SELECT auth.uid());
  v_caller_trust public.trust_level;
  v_caller_banned BOOLEAN := FALSE;
  v_target_trust public.trust_level;
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF p_target_user_id IS NULL OR p_new_level IS NULL THEN
    RAISE EXCEPTION 'p_target_user_id and p_new_level are required' USING ERRCODE = '22023';
  END IF;

  IF p_target_user_id = v_caller THEN
    RAISE EXCEPTION 'Cannot modify your own trust level' USING ERRCODE = '42501';
  END IF;

  SELECT pp.trust_level, COALESCE(umf.is_banned, FALSE)
  INTO v_caller_trust, v_caller_banned
  FROM public.public_profiles pp
  LEFT JOIN public.user_moderation_flags umf ON umf.user_id = pp.id
  WHERE pp.id = v_caller;

  IF v_caller_trust IS NULL OR v_caller_banned THEN
    RAISE EXCEPTION 'Forbidden' USING ERRCODE = '42501';
  END IF;

  SELECT trust_level
  INTO v_target_trust
  FROM public.public_profiles
  WHERE id = p_target_user_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Target user not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_caller_trust = 'admin'::public.trust_level THEN
    IF v_target_trust = 'admin'::public.trust_level OR p_new_level = 'admin'::public.trust_level THEN
      RAISE EXCEPTION 'Admin role changes must be performed via service_role / SQL console'
        USING ERRCODE = '42501';
    END IF;
  ELSIF v_caller_trust = 'keeper'::public.trust_level THEN
    IF NOT (
      v_target_trust = 'newcomer'::public.trust_level
      AND p_new_level = 'trusted'::public.trust_level
    ) THEN
      RAISE EXCEPTION 'Keepers can only promote newcomers to trusted' USING ERRCODE = '42501';
    END IF;
  ELSE
    RAISE EXCEPTION 'Forbidden: insufficient trust level' USING ERRCODE = '42501';
  END IF;

  UPDATE public.public_profiles
  SET trust_level = p_new_level,
      updated_at = now()
  WHERE id = p_target_user_id;

  RETURN jsonb_build_object(
    'ok', TRUE,
    'user_id', p_target_user_id,
    'previous_level', v_target_trust,
    'new_level', p_new_level
  );
END;
$$;

REVOKE ALL ON FUNCTION public.promote_user_trust(UUID, public.trust_level) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.promote_user_trust(UUID, public.trust_level) TO authenticated, service_role;

-- 4.6 Secure Atomic Tea Cache Creation RPC (ONLY path for creating tea caches)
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

  IF COALESCE(p_is_surprise, FALSE) = TRUE
     AND (p_moderator_content_photo_path IS NULL OR char_length(btrim(p_moderator_content_photo_path)) < 3) THEN
    RAISE EXCEPTION 'Surprise caches require a moderator content photo for pre-moderation' USING ERRCODE = '22023';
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
    NULLIF(btrim(COALESCE(p_moderator_content_photo_path, '')), '')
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

-- 4.7 Moderate Tea Cache (Keeper / Admin pre-moderation & emergency recovery)
CREATE OR REPLACE FUNCTION public.moderate_tea_cache(
  p_cache_id UUID,
  p_approve BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_caller UUID := (SELECT auth.uid());
  v_new_status public.cache_status;
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF NOT private.is_current_user_moderator() THEN
    RAISE EXCEPTION 'Forbidden: moderator privileges required' USING ERRCODE = '42501';
  END IF;

  IF p_cache_id IS NULL OR p_approve IS NULL THEN
    RAISE EXCEPTION 'p_cache_id and p_approve are required' USING ERRCODE = '22023';
  END IF;

  PERFORM 1 FROM public.tea_caches WHERE point_id = p_cache_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Tea cache not found' USING ERRCODE = 'P0002';
  END IF;

  v_new_status := CASE
    WHEN p_approve THEN 'active'::public.cache_status
    ELSE 'rejected'::public.cache_status
  END;

  UPDATE public.tea_caches
  SET approved_by_moderator = p_approve,
      approved_by = CASE WHEN p_approve THEN v_caller ELSE NULL END,
      approved_at = CASE WHEN p_approve THEN now() ELSE NULL END,
      last_verified_at = CASE WHEN p_approve THEN now() ELSE last_verified_at END,
      not_found_count = CASE WHEN p_approve THEN 0 ELSE not_found_count END,
      cache_status = v_new_status,
      updated_at = now()
  WHERE point_id = p_cache_id;

  UPDATE public.points
  SET is_quarantined = NOT p_approve,
      updated_at = now()
  WHERE id = p_cache_id;

  RETURN jsonb_build_object(
    'ok', TRUE,
    'cache_id', p_cache_id,
    'cache_status', v_new_status
  );
END;
$$;

REVOKE ALL ON FUNCTION public.moderate_tea_cache(UUID, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.moderate_tea_cache(UUID, BOOLEAN) TO authenticated, service_role;

-- 4.8 Admin User Moderation Flags RPC (Shadowban / Ban for in-app S12 panel)
CREATE OR REPLACE FUNCTION public.set_user_moderation_flags(
  p_target_user_id UUID,
  p_is_shadowbanned BOOLEAN DEFAULT NULL,
  p_is_banned BOOLEAN DEFAULT NULL,
  p_ban_reason TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_caller UUID := (SELECT auth.uid());
  v_target_trust public.trust_level;
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF NOT private.is_current_user_admin() THEN
    RAISE EXCEPTION 'Forbidden: admin privileges required' USING ERRCODE = '42501';
  END IF;

  IF p_target_user_id IS NULL THEN
    RAISE EXCEPTION 'p_target_user_id is required' USING ERRCODE = '22023';
  END IF;

  IF p_target_user_id = v_caller THEN
    RAISE EXCEPTION 'Cannot moderate your own account' USING ERRCODE = '42501';
  END IF;

  SELECT trust_level INTO v_target_trust
  FROM public.public_profiles
  WHERE id = p_target_user_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Target user not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_target_trust = 'admin'::public.trust_level THEN
    RAISE EXCEPTION 'Cannot moderate another admin via client RPC' USING ERRCODE = '42501';
  END IF;

  INSERT INTO public.user_moderation_flags (
    user_id,
    is_shadowbanned,
    is_banned,
    ban_reason,
    updated_by
  )
  VALUES (
    p_target_user_id,
    COALESCE(p_is_shadowbanned, FALSE),
    COALESCE(p_is_banned, FALSE),
    NULLIF(left(btrim(COALESCE(p_ban_reason, '')), 500), ''),
    v_caller
  )
  ON CONFLICT (user_id) DO UPDATE
  SET is_shadowbanned = COALESCE(p_is_shadowbanned, public.user_moderation_flags.is_shadowbanned),
      is_banned = COALESCE(p_is_banned, public.user_moderation_flags.is_banned),
      ban_reason = CASE
        WHEN p_ban_reason IS NOT NULL THEN NULLIF(left(btrim(p_ban_reason), 500), '')
        ELSE public.user_moderation_flags.ban_reason
      END,
      updated_by = v_caller,
      updated_at = now();

  RETURN jsonb_build_object(
    'ok', TRUE,
    'user_id', p_target_user_id
  );
END;
$$;

REVOKE ALL ON FUNCTION public.set_user_moderation_flags(UUID, BOOLEAN, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_user_moderation_flags(UUID, BOOLEAN, BOOLEAN, TEXT) TO authenticated, service_role;

-- 4.9 Privacy-Safe Spot Check-in Creation RPC (avoids RETURNING * 42501 on revoked created_at)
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
    p_tea_name,
    p_notes,
    p_photo_thumb_path,
    p_photo_full_path,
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

-- 4.10 Safe Soft-Delete RPC (eliminates RLS UPDATE ... RETURNING * visibility conflicts)
CREATE OR REPLACE FUNCTION public.soft_delete_own_record(
  p_table TEXT,
  p_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $$
DECLARE
  v_caller UUID := (SELECT auth.uid());
  v_is_mod BOOLEAN := FALSE;
  v_pt RECORD;
  v_owner UUID;
  v_vis public.point_visibility;
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF private.is_current_user_banned() THEN
    RAISE EXCEPTION 'Account is banned' USING ERRCODE = '42501';
  END IF;

  IF p_table IS NULL OR p_id IS NULL THEN
    RAISE EXCEPTION 'p_table and p_id are required' USING ERRCODE = '22023';
  END IF;

  v_is_mod := private.is_current_user_moderator();

  IF p_table = 'points' THEN
    SELECT id, author_id, visibility, editorial_status, is_partner, is_deleted
    INTO v_pt
    FROM public.points
    WHERE id = p_id
    FOR UPDATE;

    IF NOT FOUND OR v_pt.is_deleted = TRUE THEN
      RAISE EXCEPTION 'Record not found' USING ERRCODE = 'P0002';
    END IF;

    IF v_pt.visibility = 'private'::public.point_visibility THEN
      IF v_pt.author_id IS DISTINCT FROM v_caller THEN
        RAISE EXCEPTION 'Forbidden' USING ERRCODE = '42501';
      END IF;
    ELSE
      IF v_pt.author_id IS DISTINCT FROM v_caller AND NOT v_is_mod THEN
        RAISE EXCEPTION 'Forbidden' USING ERRCODE = '42501';
      END IF;

      -- Protect editorial and partner points from non-moderator deletion
      IF NOT v_is_mod
         AND (
           v_pt.editorial_status = 'verified_by_8cha'::public.editorial_status
           OR v_pt.is_partner = TRUE
         ) THEN
        RAISE EXCEPTION 'Cannot delete verified_by_8cha or partner points' USING ERRCODE = '42501';
      END IF;
    END IF;

    UPDATE public.points
    SET is_deleted = TRUE,
        updated_at = now()
    WHERE id = p_id;

  ELSIF p_table = 'spring_measurements' THEN
    SELECT sm.author_id, p.visibility
    INTO v_owner, v_vis
    FROM public.spring_measurements sm
    JOIN public.points p ON p.id = sm.point_id
    WHERE sm.id = p_id AND sm.is_deleted = FALSE
    FOR UPDATE OF sm;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Record not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_owner IS DISTINCT FROM v_caller
       AND NOT (v_is_mod AND v_vis <> 'private'::public.point_visibility) THEN
      RAISE EXCEPTION 'Forbidden' USING ERRCODE = '42501';
    END IF;

    UPDATE public.spring_measurements SET is_deleted = TRUE WHERE id = p_id;

  ELSIF p_table = 'spring_tea_reviews' THEN
    SELECT r.author_id, p.visibility
    INTO v_owner, v_vis
    FROM public.spring_tea_reviews r
    JOIN public.points p ON p.id = r.point_id
    WHERE r.id = p_id AND r.is_deleted = FALSE
    FOR UPDATE OF r;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Record not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_owner IS DISTINCT FROM v_caller
       AND NOT (v_is_mod AND v_vis <> 'private'::public.point_visibility) THEN
      RAISE EXCEPTION 'Forbidden' USING ERRCODE = '42501';
    END IF;

    UPDATE public.spring_tea_reviews SET is_deleted = TRUE WHERE id = p_id;

  ELSIF p_table = 'spot_checkins' THEN
    SELECT sc.author_id, p.visibility
    INTO v_owner, v_vis
    FROM public.spot_checkins sc
    JOIN public.points p ON p.id = sc.point_id
    WHERE sc.id = p_id AND sc.is_deleted = FALSE
    FOR UPDATE OF sc;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Record not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_owner IS DISTINCT FROM v_caller
       AND NOT (v_is_mod AND v_vis <> 'private'::public.point_visibility) THEN
      RAISE EXCEPTION 'Forbidden' USING ERRCODE = '42501';
    END IF;

    UPDATE public.spot_checkins SET is_deleted = TRUE WHERE id = p_id;

  ELSIF p_table = 'cache_finds' THEN
    SELECT cf.finder_id, p.visibility
    INTO v_owner, v_vis
    FROM public.cache_finds cf
    JOIN public.points p ON p.id = cf.cache_id
    WHERE cf.id = p_id AND cf.is_deleted = FALSE
    FOR UPDATE OF cf;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Record not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_owner IS DISTINCT FROM v_caller
       AND NOT (v_is_mod AND v_vis <> 'private'::public.point_visibility) THEN
      RAISE EXCEPTION 'Forbidden' USING ERRCODE = '42501';
    END IF;

    UPDATE public.cache_finds SET is_deleted = TRUE WHERE id = p_id;

  ELSIF p_table = 'comments' THEN
    SELECT c.author_id, p.visibility
    INTO v_owner, v_vis
    FROM public.comments c
    JOIN public.points p ON p.id = c.point_id
    WHERE c.id = p_id AND c.is_deleted = FALSE
    FOR UPDATE OF c;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Record not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_owner IS DISTINCT FROM v_caller
       AND NOT (v_is_mod AND v_vis <> 'private'::public.point_visibility) THEN
      RAISE EXCEPTION 'Forbidden' USING ERRCODE = '42501';
    END IF;

    UPDATE public.comments SET is_deleted = TRUE, updated_at = now() WHERE id = p_id;

  ELSIF p_table = 'point_photos' THEN
    SELECT ph.author_id, p.visibility
    INTO v_owner, v_vis
    FROM public.point_photos ph
    JOIN public.points p ON p.id = ph.point_id
    WHERE ph.id = p_id AND ph.is_deleted = FALSE
    FOR UPDATE OF ph;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Record not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_owner IS DISTINCT FROM v_caller
       AND NOT (v_is_mod AND v_vis <> 'private'::public.point_visibility) THEN
      RAISE EXCEPTION 'Forbidden' USING ERRCODE = '42501';
    END IF;

    UPDATE public.point_photos SET is_deleted = TRUE WHERE id = p_id;

  ELSE
    RAISE EXCEPTION 'Unsupported table for soft delete: %', p_table USING ERRCODE = '22023';
  END IF;

  RETURN jsonb_build_object(
    'ok', TRUE,
    'table', p_table,
    'id', p_id,
    'is_deleted', TRUE
  );
END;
$$;

REVOKE ALL ON FUNCTION public.soft_delete_own_record(TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.soft_delete_own_record(TEXT, UUID) TO authenticated, service_role;
