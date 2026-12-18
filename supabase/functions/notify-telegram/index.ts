// ============================================================================
// Edge Function: notify-telegram
// App: «Бананада» (от «Восьмой чаши») - Stage 5 (Hardened)
//
// Security invariants:
//   - Bounded JSON body reader (16 KB cap) blocks OOM DoS on public endpoint.
//   - Fail-closed checks on all profile & user_moderation_flags lookups.
//   - Excludes banned moderators from fetchLinkedModeratorChatIds (P0-1).
//   - Shadowban/ban isolation on emergency_report and cache_found (P1-2).
//   - Uniform `{ ok: true }` responses on unauthenticated emergency_report (no oracle).
//   - Checks recipients exist BEFORE claiming dedupe keys.
// ============================================================================

import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2.49.9";
import {
  BoundedJsonError,
  buildCacheModerationMessage,
  escapeHtml,
  formatFindActionLabel,
  parsePostgisPoint,
  readBoundedJson,
  sendTelegramMessage,
  sendTelegramPhoto,
} from "../_shared/telegram.ts";

const CORS_HEADERS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const UUID_REGEX =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function jsonResponse(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...CORS_HEADERS,
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
    },
  });
}

async function getAuthenticatedUserId(
  req: Request,
  admin: SupabaseClient,
): Promise<string | null> {
  const authHeader = req.headers.get("authorization") ?? "";
  const match = authHeader.match(/^Bearer\s+(.+)$/i);
  const token = match?.[1]?.trim();
  if (!token) return null;
  const { data, error } = await admin.auth.getUser(token);
  if (error || !data.user) return null;
  return data.user.id;
}

/**
 * Fail-closed check: returns `{ isBanned, isShadowbanned }` or `null` on DB error.
 */
async function getUserModerationFlags(
  admin: SupabaseClient,
  userId: string,
): Promise<{ isBanned: boolean; isShadowbanned: boolean } | null> {
  const { data, error } = await admin
    .from("user_moderation_flags")
    .select("is_banned, is_shadowbanned")
    .eq("user_id", userId)
    .maybeSingle();
  if (error) return null;
  return {
    isBanned: data?.is_banned === true,
    isShadowbanned: data?.is_shadowbanned === true,
  };
}

/**
 * Fail-closed moderator check (requires non-banned keeper or admin).
 */
async function isModerator(
  admin: SupabaseClient,
  userId: string,
): Promise<boolean> {
  const [profileRes, flags] = await Promise.all([
    admin.from("public_profiles").select("trust_level").eq("id", userId).maybeSingle(),
    getUserModerationFlags(admin, userId),
  ]);
  if (profileRes.error || !profileRes.data || flags === null || flags.isBanned) {
    return false;
  }
  return (
    profileRes.data.trust_level === "keeper" ||
    profileRes.data.trust_level === "admin"
  );
}

/**
 * Returns Telegram chat IDs for ALL linked, NON-BANNED moderators (fail-closed).
 */
async function fetchLinkedModeratorChatIds(admin: SupabaseClient): Promise<number[]> {
  const { data: mods, error: modsErr } = await admin
    .from("public_profiles")
    .select("id")
    .in("trust_level", ["keeper", "admin"]);

  if (modsErr || !mods || mods.length === 0) return [];
  const modIds = mods.map((m) => m.id as string);

  const [flagsRes, accountsRes] = await Promise.all([
    admin
      .from("user_moderation_flags")
      .select("user_id, is_banned")
      .in("user_id", modIds),
    admin
      .from("private_accounts")
      .select("id, telegram_user_id")
      .in("id", modIds)
      .not("telegram_user_id", "is", null),
  ]);

  // Fail-closed: if banned flags lookup fails, never send secrets to potentially banned mods
  if (flagsRes.error || accountsRes.error) return [];

  const bannedIds = new Set<string>(
    (flagsRes.data ?? [])
      .filter((f) => f.is_banned === true)
      .map((f) => f.user_id as string),
  );

  return (accountsRes.data ?? [])
    .filter((a) => !bannedIds.has(a.id as string))
    .map((a) => a.telegram_user_id as number)
    .filter((id) => typeof id === "number" && id > 0);
}

async function claimNotification(
  admin: SupabaseClient,
  eventKey: string,
): Promise<boolean> {
  const { data, error } = await admin.rpc("claim_telegram_notification", {
    p_event_key: eventKey,
  });
  if (error) {
    console.error("notify-telegram: claim_telegram_notification failed");
    return false;
  }
  return data === true;
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: CORS_HEADERS });
  }
  if (req.method !== "POST") {
    return jsonResponse({ ok: false, error: "Method not allowed" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const botToken = Deno.env.get("TELEGRAM_BOT_TOKEN");
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse({ ok: false, error: "Server configuration error" }, 500);
  }

  let body: Record<string, unknown>;
  try {
    body = await readBoundedJson(req, 16 * 1024);
  } catch (err) {
    if (err instanceof BoundedJsonError) {
      return jsonResponse({ ok: false, error: err.message }, err.status);
    }
    return jsonResponse({ ok: false, error: "Invalid JSON body" }, 400);
  }

  const action = typeof body.action === "string" ? body.action.trim() : "";
  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  try {
    // 5. Short-lived signed URL for private moderator container photo (keeper/admin ONLY)
    if (action === "get_secret_photo_url") {
      const userId = await getAuthenticatedUserId(req, admin);
      if (!userId || !(await isModerator(admin, userId))) {
        return jsonResponse({ ok: false, error: "Forbidden" }, 403);
      }

      const pointId = typeof body.point_id === "string" ? body.point_id.trim() : "";
      if (!UUID_REGEX.test(pointId)) {
        return jsonResponse({ ok: false, error: "Invalid point_id" }, 400);
      }

      const { data: secret, error: secretErr } = await admin
        .from("tea_cache_secrets")
        .select("moderator_content_photo_path")
        .eq("cache_id", pointId)
        .maybeSingle();

      if (secretErr) {
        return jsonResponse({ ok: false, error: "Database error" }, 500);
      }

      const photoPath = secret?.moderator_content_photo_path as string | null | undefined;
      if (!photoPath) {
        return jsonResponse({ ok: true, signed_url: null }, 200);
      }

      const { data: signed, error: signErr } = await admin.storage
        .from("cache-secrets-media")
        .createSignedUrl(photoPath, 120);

      if (signErr || !signed?.signedUrl) {
        return jsonResponse({ ok: false, error: "Failed to sign photo URL" }, 500);
      }
      return jsonResponse({ ok: true, signed_url: signed.signedUrl }, 200);
    }

    if (!botToken) {
      return jsonResponse({ ok: true }, 200);
    }

    // 1. New tea cache pending pre-moderation
    if (action === "cache_pending") {
      const userId = await getAuthenticatedUserId(req, admin);
      if (!userId) {
        return jsonResponse({ ok: false, error: "Unauthorized" }, 401);
      }

      const callerFlags = await getUserModerationFlags(admin, userId);
      if (callerFlags === null || callerFlags.isBanned) {
        return jsonResponse({ ok: false, error: "Forbidden" }, 403);
      }

      const pointId = typeof body.point_id === "string" ? body.point_id.trim() : "";
      if (!UUID_REGEX.test(pointId)) {
        return jsonResponse({ ok: false, error: "Invalid point_id" }, 400);
      }

      const { data: point, error: ptErr } = await admin
        .from("points")
        .select("id, title, description, author_id, is_deleted")
        .eq("id", pointId)
        .eq("point_type", "cache")
        .maybeSingle();

      const callerIsMod = await isModerator(admin, userId);
      if (
        ptErr ||
        !point ||
        point.is_deleted === true ||
        (point.author_id !== userId && !callerIsMod)
      ) {
        return jsonResponse({ ok: false, error: "Forbidden" }, 403);
      }

      const { data: cache, error: cacheErr } = await admin
        .from("tea_caches")
        .select(
          "cache_mode, cache_format, cache_status, radius_meters, is_surprise, public_content_desc, hint_text, shelf_venue_name, shelf_venue_address, shelf_hours",
        )
        .eq("point_id", pointId)
        .maybeSingle();

      if (cacheErr || !cache || cache.cache_status !== "pending_moderation") {
        return jsonResponse({ ok: true }, 200);
      }

      const modChatIds = await fetchLinkedModeratorChatIds(admin);
      if (modChatIds.length === 0) {
        return jsonResponse({ ok: true }, 200);
      }

      const claimed = await claimNotification(admin, `cache_pending:${pointId}`);
      if (!claimed) {
        return jsonResponse({ ok: true }, 200);
      }

      const [{ data: author }, { data: secret }, { data: pubPhoto }] = await Promise.all([
        admin
          .from("public_profiles")
          .select("display_name, trust_level")
          .eq("id", point.author_id)
          .maybeSingle(),
        admin
          .from("tea_cache_secrets")
          .select("exact_location, moderator_content_photo_path")
          .eq("cache_id", pointId)
          .maybeSingle(),
        admin
          .from("point_photos")
          .select("full_path")
          .eq("point_id", pointId)
          .eq("is_deleted", false)
          .order("sort_order", { ascending: true })
          .limit(1)
          .maybeSingle(),
      ]);

      const secretPath = secret?.moderator_content_photo_path as string | null | undefined;
      let photoUrl: string | null = null;
      if (secretPath) {
        const { data: signed } = await admin.storage
          .from("cache-secrets-media")
          .createSignedUrl(secretPath, 600);
        photoUrl = signed?.signedUrl ?? null;
      } else if (pubPhoto?.full_path) {
        photoUrl = `${supabaseUrl.replace(/\/+$/, "")}/storage/v1/object/public/point-photos/${pubPhoto.full_path}`;
      }

      const exactCoords = parsePostgisPoint(secret?.exact_location);
      const { html, replyMarkup } = buildCacheModerationMessage({
        pointId,
        title: point.title as string,
        authorName: (author?.display_name as string) ?? "Участник",
        authorTrust: (author?.trust_level as string) ?? "trusted",
        cacheMode: cache.cache_mode as string,
        cacheFormat: cache.cache_format as string,
        cacheStatus: cache.cache_status as string,
        radiusMeters: (cache.radius_meters as number) ?? 0,
        isSurprise: cache.is_surprise === true,
        publicContentDesc: cache.public_content_desc as string | null,
        hintText: cache.hint_text as string | null,
        description: point.description as string | null,
        shelfVenueName: cache.shelf_venue_name as string | null,
        shelfVenueAddress: cache.shelf_venue_address as string | null,
        shelfHours: cache.shelf_hours as string | null,
        exactLat: exactCoords?.lat,
        exactLng: exactCoords?.lng,
        hasSecretPhoto: Boolean(secretPath),
      });

      for (const chatId of modChatIds) {
        if (photoUrl) {
          await sendTelegramPhoto(botToken, chatId, photoUrl, html, replyMarkup);
        } else {
          await sendTelegramMessage(botToken, chatId, html, replyMarkup);
        }
      }

      return jsonResponse({ ok: true }, 200);
    }

    // 2. Emergency suspicious cache alert (uniform `{ ok: true }` response; zero oracle; shadowban-safe)
    if (action === "emergency_report") {
      const cacheId = typeof body.cache_id === "string" ? body.cache_id.trim() : "";
      if (!UUID_REGEX.test(cacheId)) {
        return jsonResponse({ ok: true }, 200);
      }

      // Only alert if the cache was ACTUALLY transitioned to emergency_hidden (blocks shadowbanned trolls!)
      const { data: cacheRow, error: cacheErr } = await admin
        .from("tea_caches")
        .select("cache_status")
        .eq("point_id", cacheId)
        .maybeSingle();

      if (cacheErr || cacheRow?.cache_status !== "emergency_hidden") {
        return jsonResponse({ ok: true }, 200);
      }

      const tenMinutesAgo = new Date(Date.now() - 10 * 60 * 1000).toISOString();
      const { data: report } = await admin
        .from("reports")
        .select("id, details, reporter_id, created_at")
        .eq("target_type", "point")
        .eq("target_id", cacheId)
        .eq("is_emergency_suspicious", true)
        .eq("status", "open")
        .gte("created_at", tenMinutesAgo)
        .order("created_at", { ascending: false })
        .limit(1)
        .maybeSingle();

      if (!report?.id) {
        return jsonResponse({ ok: true }, 200);
      }

      if (report.reporter_id) {
        const repFlags = await getUserModerationFlags(admin, report.reporter_id as string);
        if (repFlags === null || repFlags.isBanned || repFlags.isShadowbanned) {
          return jsonResponse({ ok: true }, 200);
        }
      }

      const modChatIds = await fetchLinkedModeratorChatIds(admin);
      if (modChatIds.length === 0) {
        return jsonResponse({ ok: true }, 200);
      }

      const claimed = await claimNotification(admin, `emergency_report:${report.id}`);
      if (!claimed) {
        return jsonResponse({ ok: true }, 200);
      }

      const { data: point } = await admin
        .from("points")
        .select("title")
        .eq("id", cacheId)
        .maybeSingle();

      const html =
        `🚨 <b>ЭКСТРЕННЫЙ СИГНАЛ: подозрительный предмет!</b>\n\n` +
        `<b>Тайник:</b> ${escapeHtml((point?.title as string) ?? cacheId)}\n` +
        `Тайник уже автоматически скрыт с карты.\n` +
        (report.details
          ? `<b>Комментарий:</b> ${escapeHtml((report.details as string).slice(0, 400))}\n`
          : "");

      const replyMarkup = {
        inline_keyboard: [
          [
            { text: "🛡️ Подтвердить скрытие", callback_data: `rh:${report.id}` },
            { text: "♻️ Ложная тревога, вернуть", callback_data: `rd:${report.id}` },
          ],
        ],
      };

      for (const chatId of modChatIds) {
        await sendTelegramMessage(botToken, chatId, html, replyMarkup);
      }
      return jsonResponse({ ok: true }, 200);
    }

    // 3. Cache found / replenished / not_found -> notify cache author (shadowban/ban-safe, fresh <= 10m)
    if (action === "cache_found") {
      const userId = await getAuthenticatedUserId(req, admin);
      if (!userId) {
        return jsonResponse({ ok: false, error: "Unauthorized" }, 401);
      }

      const finderFlags = await getUserModerationFlags(admin, userId);
      if (finderFlags === null || finderFlags.isBanned || finderFlags.isShadowbanned) {
        return jsonResponse({ ok: true }, 200);
      }

      const findId = typeof body.find_id === "string" ? body.find_id.trim() : "";
      if (!UUID_REGEX.test(findId)) {
        return jsonResponse({ ok: false, error: "Invalid find_id" }, 400);
      }

      const tenMinutesAgo = new Date(Date.now() - 10 * 60 * 1000).toISOString();
      const { data: find } = await admin
        .from("cache_finds")
        .select("id, cache_id, finder_id, action_type, note, created_at")
        .eq("id", findId)
        .eq("is_deleted", false)
        .gte("created_at", tenMinutesAgo)
        .maybeSingle();

      if (!find || find.finder_id !== userId) {
        return jsonResponse({ ok: true }, 200);
      }

      const [{ data: point }, { data: finder }] = await Promise.all([
        admin.from("points").select("title, author_id").eq("id", find.cache_id).maybeSingle(),
        admin.from("public_profiles").select("display_name").eq("id", find.finder_id).maybeSingle(),
      ]);

      const authorId = point?.author_id as string | null | undefined;
      if (!authorId || authorId === find.finder_id) {
        return jsonResponse({ ok: true }, 200);
      }

      const { data: authorAccount } = await admin
        .from("private_accounts")
        .select("telegram_user_id, notify_cache_found")
        .eq("id", authorId)
        .maybeSingle();

      const tgId = authorAccount?.telegram_user_id as number | null | undefined;
      if (!tgId || authorAccount?.notify_cache_found !== true) {
        return jsonResponse({ ok: true }, 200);
      }

      const claimed = await claimNotification(admin, `cache_find:${findId}`);
      if (!claimed) {
        return jsonResponse({ ok: true }, 200);
      }

      const html =
        `🎁 <b>Новая отметка у твоего тайника!</b>\n\n` +
        `<b>Тайник:</b> ${escapeHtml((point?.title as string) ?? "Чайный тайник")}\n` +
        `<b>Участник:</b> ${escapeHtml((finder?.display_name as string) ?? "Чайный путник")}\n` +
        `<b>Статус:</b> ${escapeHtml(formatFindActionLabel(find.action_type as string))}` +
        (find.note ? `\n<b>Заметка:</b> ${escapeHtml((find.note as string).slice(0, 300))}` : "");

      await sendTelegramMessage(botToken, tgId, html);
      return jsonResponse({ ok: true }, 200);
    }

    // 4. In-app moderation decision -> notify cache author
    if (action === "cache_moderated") {
      const userId = await getAuthenticatedUserId(req, admin);
      if (!userId || !(await isModerator(admin, userId))) {
        return jsonResponse({ ok: false, error: "Forbidden" }, 403);
      }

      const pointId = typeof body.point_id === "string" ? body.point_id.trim() : "";
      if (!UUID_REGEX.test(pointId)) {
        return jsonResponse({ ok: false, error: "Invalid point_id" }, 400);
      }

      const [{ data: point }, { data: cache }] = await Promise.all([
        admin.from("points").select("title, author_id").eq("id", pointId).maybeSingle(),
        admin.from("tea_caches").select("cache_status, updated_at").eq("point_id", pointId).maybeSingle(),
      ]);

      if (!point?.author_id || !cache) {
        return jsonResponse({ ok: true }, 200);
      }

      const status = cache.cache_status as string;
      if (status !== "active" && status !== "rejected") {
        return jsonResponse({ ok: true }, 200);
      }

      const { data: authorAccount } = await admin
        .from("private_accounts")
        .select("telegram_user_id")
        .eq("id", point.author_id)
        .maybeSingle();

      const tgId = authorAccount?.telegram_user_id as number | null | undefined;
      if (!tgId) {
        return jsonResponse({ ok: true }, 200);
      }

      const updatedAtTag = String(cache.updated_at ?? "").slice(0, 19);
      const claimed = await claimNotification(
        admin,
        `cache_moderated:${pointId}:${status}:${updatedAtTag}`,
      );
      if (!claimed) {
        return jsonResponse({ ok: true }, 200);
      }

      const html =
        status === "active"
          ? `✅ Твой чайный тайник «<b>${escapeHtml(point.title as string)}</b>» одобрен модератором и уже появился на карте «Бананады»!`
          : `❌ Чайный тайник «<b>${escapeHtml(point.title as string)}</b>» не прошёл проверку модератора и скрыт с карты.`;

      await sendTelegramMessage(botToken, tgId, html);
      return jsonResponse({ ok: true }, 200);
    }

    return jsonResponse({ ok: false, error: "Unknown action" }, 400);
  } catch (err) {
    console.error(
      "notify-telegram unhandled error:",
      err instanceof Error ? err.name : "UnknownError",
    );
    return jsonResponse({ ok: false, error: "Internal server error" }, 500);
  }
});
