// Edge Function: `telegram-auth` (Hardened)
// App: «Бананада» (от «Восьмой чаши»)
// Handles passwordless Telegram Bot auth challenge flow:
//   - action: "start"       -> per-IP + global throttled auth_<32-hex> challenge + originating poll_secret
//   - action: "poll"        -> checks & atomically consumes explicitly-confirmed challenge, returns magiclink token_hash
//   - action: "verify_code" -> verifies challenge-salted 6-digit backup code from @bananada_bot

import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2.49.9";
import {
  BoundedJsonError,
  randomHex,
  readBoundedJson,
  sha256Hex,
} from "../_shared/telegram.ts";

const BOT_USERNAME = "bananada_bot";
const CHALLENGE_TTL_MS = 5 * 60 * 1000;
const CHALLENGE_REGEX = /^auth_[a-f0-9]{32}$/;
const POLL_SECRET_REGEX = /^[a-f0-9]{48}$/;
const BACKUP_CODE_REGEX = /^\d{6}$/;
const PER_IP_PER_MINUTE_LIMIT = 10;
const GLOBAL_AUTH_PER_MINUTE_LIMIT = 120;

const CORS_HEADERS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function jsonResponse(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...CORS_HEADERS,
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
      Pragma: "no-cache",
    },
  });
}

function extractClientIp(req: Request): string {
  const cfIp = req.headers.get("cf-connecting-ip")?.trim();
  if (cfIp) return cfIp;
  const realIp = req.headers.get("x-real-ip")?.trim();
  if (realIp) return realIp;
  const xff = req.headers.get("x-forwarded-for");
  if (xff) {
    const first = xff.split(",")[0]?.trim();
    if (first) return first;
  }
  return "unknown";
}

async function resolveOrCreateTelegramUserEmail(
  admin: SupabaseClient,
  telegramUserId: number,
  existingUserId: string | null,
  displayName: string,
): Promise<{ email: string; userId: string; isNewUser: boolean } | { banned: true } | null> {
  const syntheticEmail = `tg_${telegramUserId}@telegram.bananada.app`;

  // 1. Existing linked user (preserves Email + Telegram unified account without duplicates)
  if (existingUserId) {
    const { data: userRes, error: userErr } = await admin.auth.admin.getUserById(
      existingUserId,
    );
    if (userErr || !userRes.user?.email) {
      console.error("telegram-auth: getUserById failed for linked account");
      return null;
    }
    return {
      email: userRes.user.email,
      userId: existingUserId,
      isNewUser: false,
    };
  }

  // 2. Check if a legitimate server-created synthetic Telegram account already exists
  const { data: existingAcc, error: accErr } = await admin
    .from("private_accounts")
    .select("id")
    .eq("email_normalized", syntheticEmail)
    .maybeSingle();

  if (accErr) {
    console.error("telegram-auth: private_accounts lookup failed");
    return null;
  }

  if (existingAcc?.id) {
    const uid = existingAcc.id as string;
    const { data: modRow, error: modErr } = await admin
      .from("user_moderation_flags")
      .select("is_banned")
      .eq("user_id", uid)
      .maybeSingle();

    if (modErr) {
      console.error("telegram-auth: moderation flags lookup failed");
      return null;
    }
    if (modRow?.is_banned === true) {
      return { banned: true };
    }

    const { data: userRes, error: userErr } = await admin.auth.admin.getUserById(uid);
    if (userErr || !userRes.user?.email) {
      return null;
    }

    // Strict P0-1 anti-pre-hijack guard: only trust accounts created by telegram-auth
    const appOrigin = userRes.user.app_metadata?.auth_origin;
    if (
      appOrigin !== "telegram_bot" ||
      userRes.user.email.toLowerCase() !== syntheticEmail
    ) {
      console.error("telegram-auth: rejected untrusted synthetic email owner");
      return null;
    }

    const { error: relinkErr } = await admin
      .from("private_accounts")
      .update({ telegram_user_id: telegramUserId })
      .eq("id", uid);

    if (relinkErr) {
      console.error("telegram-auth: relink telegram_user_id failed");
      return null;
    }

    return { email: userRes.user.email, userId: uid, isNewUser: false };
  }

  // 3. Brand new Telegram-first user (immutable server app_metadata.auth_origin)
  const { data: created, error: createErr } = await admin.auth.admin.createUser({
    email: syntheticEmail,
    email_confirm: true,
    app_metadata: {
      auth_origin: "telegram_bot",
      telegram_user_id: telegramUserId,
    },
    user_metadata: {
      display_name: displayName,
    },
  });

  if (createErr || !created.user) {
    console.error("telegram-auth: createUser failed");
    return null;
  }

  const newUid = created.user.id;
  const { error: bindErr } = await admin
    .from("private_accounts")
    .update({ telegram_user_id: telegramUserId })
    .eq("id", newUid);

  if (bindErr) {
    console.error("telegram-auth: failed to bind telegram_user_id on new user");
    return null;
  }

  return { email: syntheticEmail, userId: newUid, isNewUser: true };
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") {
    return jsonResponse({ error: "Method Not Allowed" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse({ error: "Server configuration error" }, 500);
  }

  let body: Record<string, unknown>;
  try {
    body = await readBoundedJson(req, 4 * 1024);
  } catch (err) {
    if (err instanceof BoundedJsonError) {
      return jsonResponse({ error: err.message }, err.status);
    }
    return jsonResponse({ error: "Invalid JSON" }, 400);
  }

  const action = typeof body.action === "string" ? body.action : "";
  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  try {
    // 1. Start a new Telegram login challenge
    if (action === "start") {
      // Fail-closed feature flag check
      const { data: cfg, error: cfgErr } = await admin
        .from("app_config")
        .select("feature_flags")
        .eq("id", 1)
        .maybeSingle();

      if (cfgErr || !cfg) {
        console.error("telegram-auth: failed to load app_config");
        return jsonResponse({ error: "Temporary server error" }, 500);
      }

      const flags =
        cfg.feature_flags && typeof cfg.feature_flags === "object"
          ? (cfg.feature_flags as Record<string, unknown>)
          : {};
      if (flags.telegram_auth_enabled === false) {
        return jsonResponse(
          { error: "Telegram sign-in is temporarily disabled" },
          503,
        );
      }

      const oneMinAgo = new Date(Date.now() - 60 * 1000).toISOString();
      const ipHash = await sha256Hex(`tg_auth_ip:${extractClientIp(req)}`);

      // Per-IP rate limit (prevents single attacker from blocking other users)
      const { count: ipCount, error: ipCountErr } = await admin
        .from("auth_challenges")
        .select("id", { count: "exact", head: true })
        .like("challenge_code", "auth\\_%")
        .eq("requester_ip_hash", ipHash)
        .gte("created_at", oneMinAgo);

      if (ipCountErr) {
        console.error("telegram-auth: per-IP rate count failed");
        return jsonResponse({ error: "Temporary server error" }, 500);
      }
      if ((ipCount ?? 0) >= PER_IP_PER_MINUTE_LIMIT) {
        return jsonResponse(
          { error: "Too many login attempts. Try again in a minute." },
          429,
        );
      }

      // Separate global circuit breaker scoped strictly to auth_% rows
      const { count: globalCount, error: globalCountErr } = await admin
        .from("auth_challenges")
        .select("id", { count: "exact", head: true })
        .like("challenge_code", "auth\\_%")
        .gte("created_at", oneMinAgo);

      if (globalCountErr) {
        console.error("telegram-auth: global rate count failed");
        return jsonResponse({ error: "Temporary server error" }, 500);
      }
      if ((globalCount ?? 0) >= GLOBAL_AUTH_PER_MINUTE_LIMIT) {
        return jsonResponse(
          { error: "Too many login attempts. Try again in a minute." },
          429,
        );
      }

      // Opportunistic cleanup of expired auth challenges older than 2 hours
      const twoHoursAgo = new Date(Date.now() - 2 * 60 * 60 * 1000).toISOString();
      await admin
        .from("auth_challenges")
        .delete()
        .like("challenge_code", "auth\\_%")
        .lt("expires_at", twoHoursAgo);

      const challengeCode = `auth_${randomHex(16)}`;
      const pollSecret = randomHex(24);
      const pollSecretHash = await sha256Hex(pollSecret);
      const expiresAt = new Date(Date.now() + CHALLENGE_TTL_MS).toISOString();

      const { error: insertErr } = await admin.from("auth_challenges").insert({
        challenge_code: challengeCode,
        poll_secret_hash: pollSecretHash,
        requester_ip_hash: ipHash,
        status: "pending",
        expires_at: expiresAt,
      });

      if (insertErr) {
        console.error("telegram-auth: insert challenge failed");
        return jsonResponse({ error: "Could not start Telegram sign-in" }, 500);
      }

      return jsonResponse({
        challenge_code: challengeCode,
        poll_secret: pollSecret,
        deep_link: `https://t.me/${BOT_USERNAME}?start=${challengeCode}`,
        expires_at: expiresAt,
      });
    }

    // 2. Poll or verify 6-digit challenge-salted backup code
    if (action === "poll" || action === "verify_code") {
      const challengeCode =
        typeof body.challenge_code === "string"
          ? body.challenge_code.trim().toLowerCase()
          : "";
      const pollSecret =
        typeof body.poll_secret === "string"
          ? body.poll_secret.trim().toLowerCase()
          : "";

      if (
        !CHALLENGE_REGEX.test(challengeCode) ||
        !POLL_SECRET_REGEX.test(pollSecret)
      ) {
        return jsonResponse({ status: "invalid" }, 400);
      }

      let backupCodeHash: string | null = null;
      if (action === "verify_code") {
        const backupCode =
          typeof body.backup_code === "string" ? body.backup_code.trim() : "";
        if (!BACKUP_CODE_REGEX.test(backupCode)) {
          return jsonResponse({ status: "wrong_code", attempts_left: 5 }, 200);
        }
        backupCodeHash = await sha256Hex(`${challengeCode}:${backupCode}`);
      }

      const pollSecretHash = await sha256Hex(pollSecret);
      const { data: consumed, error: rpcErr } = await admin.rpc(
        "consume_telegram_auth_challenge",
        {
          p_code: challengeCode,
          p_poll_secret_hash: pollSecretHash,
          p_backup_code_hash: backupCodeHash,
        },
      );

      if (rpcErr || !consumed || typeof consumed !== "object") {
        console.error("telegram-auth: consume_telegram_auth_challenge failed");
        return jsonResponse({ error: "Verification failed" }, 500);
      }

      const status = (consumed as { status?: string }).status ?? "invalid";
      if (status !== "consumed") {
        const attemptsLeft = (consumed as { attempts_left?: number }).attempts_left;
        return jsonResponse(
          attemptsLeft !== undefined
            ? { status, attempts_left: attemptsLeft }
            : { status },
          200,
        );
      }

      const telegramUserId = Number(
        (consumed as { telegram_user_id?: number }).telegram_user_id,
      );
      const existingUserId =
        typeof (consumed as { existing_user_id?: unknown }).existing_user_id === "string"
          ? ((consumed as { existing_user_id: string }).existing_user_id)
          : null;
      const displayName =
        typeof (consumed as { telegram_display_name?: unknown }).telegram_display_name ===
        "string"
          ? (consumed as { telegram_display_name: string }).telegram_display_name
          : "Чайный путник";

      const resolved = await resolveOrCreateTelegramUserEmail(
        admin,
        telegramUserId,
        existingUserId,
        displayName,
      );

      if (!resolved) {
        return jsonResponse({ error: "Could not complete sign-in" }, 500);
      }
      if ("banned" in resolved) {
        return jsonResponse({ status: "banned" }, 200);
      }

      const { data: linkData, error: linkErr } = await admin.auth.admin.generateLink({
        type: "magiclink",
        email: resolved.email,
      });

      const tokenHash = linkData?.properties?.hashed_token;
      if (linkErr || !tokenHash) {
        console.error("telegram-auth: generateLink failed");
        return jsonResponse({ error: "Could not issue auth session" }, 500);
      }

      return jsonResponse({
        status: "verified",
        token_hash: tokenHash,
        is_new_user: resolved.isNewUser,
      });
    }

    return jsonResponse({ error: "Unknown action" }, 400);
  } catch (err) {
    console.error(
      "telegram-auth unhandled error:",
      err instanceof Error ? err.name : "UnknownError",
    );
    return jsonResponse({ error: "Internal server error" }, 500);
  }
});
