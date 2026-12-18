// Edge Function: `delete-account` (Hardened)
// App: «Бананада» (от «Восьмой чаши»)
// Self-service account deletion (TZ 3.5 & store compliance):
// - validates live JWT via auth.getUser(token)
// - blocks banned accounts (prevents ban evasion) and admin accounts (prevents lockout)
// - deletes personal private & friends_only points and cleans up personal Storage files
// - deletes auth.users cleanly (reports cascade cleanly after Migration 12)

import { createClient } from "npm:@supabase/supabase-js@2.49.9";
import { BoundedJsonError, readBoundedJson } from "../_shared/telegram.ts";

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

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") {
    return jsonResponse({ error: "Method Not Allowed" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  if (!supabaseUrl || !serviceRoleKey || !anonKey) {
    return jsonResponse({ error: "Server configuration error" }, 500);
  }

  const authHeader = req.headers.get("authorization") ?? "";
  const match = authHeader.match(/^Bearer\s+(.+)$/i);
  if (!match) {
    return jsonResponse({ error: "Authentication required" }, 401);
  }

  let body: Record<string, unknown>;
  try {
    body = await readBoundedJson(req, 1024);
  } catch (err) {
    if (err instanceof BoundedJsonError) {
      return jsonResponse({ error: err.message }, err.status);
    }
    return jsonResponse({ error: "Invalid JSON" }, 400);
  }

  if (body.confirm !== "DELETE") {
    return jsonResponse({ error: "Confirmation required" }, 400);
  }

  const userClient = createClient(supabaseUrl, anonKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: userRes, error: authErr } = await userClient.auth.getUser(match[1]);
  if (authErr || !userRes.user) {
    return jsonResponse({ error: "Invalid or expired session" }, 401);
  }

  const uid = userRes.user.id;
  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  // Fail-closed check: block admin self-lockout and block banned-user ban evasion
  const [profRes, modRes] = await Promise.all([
    admin.from("public_profiles").select("trust_level").eq("id", uid).maybeSingle(),
    admin
      .from("user_moderation_flags")
      .select("is_banned")
      .eq("user_id", uid)
      .maybeSingle(),
  ]);

  if (profRes.error || modRes.error) {
    return jsonResponse({ error: "Could not verify profile" }, 500);
  }
  if (profRes.data?.trust_level === "admin") {
    return jsonResponse(
      { error: "Аккаунт администратора нельзя удалить из приложения." },
      403,
    );
  }
  if (modRes.data?.is_banned === true) {
    return jsonResponse(
      { error: "Удаление заблокированного аккаунта выполняется через модератора." },
      403,
    );
  }

  // Collect personal media paths (photos attached to personal points + pending uploads)
  // before deleting DB rows so private Storage objects do not leak.
  const personalPointPhotoPaths: string[] = [];
  const { data: personalPoints } = await admin
    .from("points")
    .select("id")
    .eq("author_id", uid)
    .in("visibility", ["private", "friends_only"]);

  const personalPointIds = (personalPoints ?? []).map((p) => p.id as string);
  if (personalPointIds.length > 0) {
    const { data: personalPhotos } = await admin
      .from("point_photos")
      .select("thumb_path, full_path")
      .in("point_id", personalPointIds);

    for (const ph of personalPhotos ?? []) {
      if (typeof ph.thumb_path === "string" && ph.thumb_path) {
        personalPointPhotoPaths.push(ph.thumb_path);
      }
      if (typeof ph.full_path === "string" && ph.full_path) {
        personalPointPhotoPaths.push(ph.full_path);
      }
    }
  }

  const { data: pendingUploads } = await admin
    .from("media_uploads")
    .select("bucket, object_path")
    .eq("user_id", uid)
    .eq("status", "pending");

  // Delete personal private & friends_only points
  if (personalPointIds.length > 0) {
    const { error: privErr } = await admin
      .from("points")
      .delete()
      .eq("author_id", uid)
      .in("visibility", ["private", "friends_only"]);

    if (privErr) {
      console.error("delete-account: private points cleanup failed");
      return jsonResponse({ error: "Could not delete private data" }, 500);
    }
  }

  // Delete auth user (cascades private_accounts, auth_challenges, entitlements;
  // public points & reports stay safe via ON DELETE SET NULL after Migration 12)
  const { error: delErr } = await admin.auth.admin.deleteUser(uid);
  if (delErr) {
    console.error("delete-account: deleteUser failed");
    return jsonResponse({ error: "Could not delete account" }, 500);
  }

  // Best-effort Storage cleanup for personal & pending files
  const byBucket = new Map<string, string[]>();
  if (personalPointPhotoPaths.length > 0) {
    byBucket.set("point-photos", personalPointPhotoPaths);
  }
  for (const row of pendingUploads ?? []) {
    const bucket = typeof row.bucket === "string" ? row.bucket : "";
    const objPath = typeof row.object_path === "string" ? row.object_path : "";
    if (!bucket || !objPath) continue;
    const list = byBucket.get(bucket) ?? [];
    list.push(objPath);
    byBucket.set(bucket, list);
  }
  for (const [bucket, paths] of byBucket.entries()) {
    try {
      const uniquePaths = Array.from(new Set(paths));
      if (uniquePaths.length > 0) {
        await admin.storage.from(bucket).remove(uniquePaths);
      }
    } catch {
      // Best-effort post-delete storage cleanup
    }
  }

  return jsonResponse({ ok: true });
});
