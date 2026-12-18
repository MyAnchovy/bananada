// ============================================================================
// Edge Function: upload-photo
// App: «Бананада» (от «Восьмой чаши») — Stage 4
//
// Security Pipeline:
//   1. Top-level error boundary preserving CORS headers & hiding internals.
//   2. Explicit JWT validation via auth.getUser(token) (ES256 & HS256).
//   3. Strict Content-Length validation + bounded streaming reader (anti-OOM).
//   4. Binary magic-bytes inspection, CRC-32 validation & full EXIF/GPS/XMP strip.
//   5. Post-strip size re-check (prevents +1 RIFF padding overflow).
//   6. Atomic quota reservation via reserve_media_upload_quota() (advisory lock).
//   7. UUID-named upload to `point-photos` or private `cache-secrets-media`
//      with full rollback of BOTH Storage objects and reserved DB rows on error.
// ============================================================================

import { createClient } from "npm:@supabase/supabase-js@2.49.9";
import {
  ImageValidationError,
  stripImageMetadata,
  type StrippedImage,
} from "./exif_strip.ts";

const MAX_FULL_BYTES = 2 * 1024 * 1024; // 2 MB
const MAX_THUMB_BYTES = 400 * 1024; // 400 KB
const MAX_REQUEST_BYTES = 3 * 1024 * 1024; // 3 MB hard streaming cap

const CORS_HEADERS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

class RequestBodyError extends Error {
  readonly status: number;

  constructor(message: string, status: number) {
    super(message);
    this.name = "RequestBodyError";
    this.status = status;
  }
}

interface QuotaReservationResult {
  ok: boolean;
  status?: number;
  error?: string;
  trust_level?: string;
  daily_limit?: number;
  used_today?: number;
}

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

/**
 * Reads req.body via a bounded streaming reader that aborts immediately if
 * cumulative bytes exceed maxBytes (protects against chunked transfer OOM).
 */
async function readBoundedBody(
  req: Request,
  maxBytes: number,
): Promise<Uint8Array> {
  if (!req.body) {
    throw new RequestBodyError("Empty request body", 400);
  }

  const reader = req.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;

  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      if (!value || value.byteLength === 0) continue;

      total += value.byteLength;
      if (total > maxBytes) {
        try {
          await reader.cancel("Payload exceeds maximum allowed size");
        } catch {
          // Ignore cancel errors on already-closed streams
        }
        throw new RequestBodyError("Request payload too large", 413);
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }

  if (total === 0) {
    throw new RequestBodyError("Empty request body", 400);
  }

  const out = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    out.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return out;
}

async function handleRequest(req: Request): Promise<Response> {
  // Handle CORS preflight
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: CORS_HEADERS });
  }

  if (req.method !== "POST") {
    return jsonResponse({ ok: false, error: "Method not allowed" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    console.error("upload-photo: missing SUPABASE_URL or SUPABASE_SERVICE_ROLE_KEY");
    return jsonResponse({ ok: false, error: "Server configuration error" }, 500);
  }

  // 1. Strict Bearer JWT Extraction
  const authHeader = req.headers.get("authorization") ?? "";
  const match = authHeader.match(/^Bearer\s+(.+)$/i);
  const token = match?.[1]?.trim();
  if (!token) {
    return jsonResponse(
      { ok: false, error: "Missing or invalid Authorization header" },
      401,
    );
  }

  // 2. Strict Content-Length & Content-Type Pre-Validation
  const contentLengthHeader = req.headers.get("content-length");
  if (contentLengthHeader !== null) {
    const trimmedLen = contentLengthHeader.trim();
    if (!/^\d+$/.test(trimmedLen)) {
      return jsonResponse({ ok: false, error: "Invalid Content-Length header" }, 400);
    }
    const parsedLength = Number(trimmedLen);
    if (!Number.isSafeInteger(parsedLength) || parsedLength < 0) {
      return jsonResponse({ ok: false, error: "Invalid Content-Length header" }, 400);
    }
    if (parsedLength > MAX_REQUEST_BYTES) {
      return jsonResponse({ ok: false, error: "Request payload too large" }, 413);
    }
  }

  const contentType = req.headers.get("content-type") ?? "";
  if (!contentType.toLowerCase().includes("multipart/form-data")) {
    return jsonResponse(
      { ok: false, error: "Content-Type must be multipart/form-data" },
      400,
    );
  }

  const adminClient = createClient(supabaseUrl, serviceRoleKey, {
    auth: {
      persistSession: false,
      autoRefreshToken: false,
    },
  });

  // 3. Validate caller JWT directly against Supabase Auth
  const {
    data: { user },
    error: authError,
  } = await adminClient.auth.getUser(token);

  if (authError || !user) {
    return jsonResponse({ ok: false, error: "Unauthorized" }, 401);
  }

  const userId = user.id;

  // 4. Read request body via bounded streaming reader (blocks chunked OOM) & parse formData
  let formData: FormData;
  try {
    const boundedBytes = await readBoundedBody(req, MAX_REQUEST_BYTES);
    const boundedReq = new Request(req.url, {
      method: "POST",
      headers: { "content-type": contentType },
      body: boundedBytes,
    });
    formData = await boundedReq.formData();
  } catch (err) {
    if (err instanceof RequestBodyError) {
      return jsonResponse({ ok: false, error: err.message }, err.status);
    }
    return jsonResponse({ ok: false, error: "Malformed multipart/form-data body" }, 400);
  }

  const rawPurpose = formData.get("purpose");
  if (rawPurpose !== null && typeof rawPurpose !== "string") {
    return jsonResponse({ ok: false, error: "'purpose' must be a string" }, 400);
  }
  const purpose =
    typeof rawPurpose === "string" && rawPurpose.trim() !== ""
      ? rawPurpose.trim()
      : "point";

  if (purpose !== "point" && purpose !== "cache_secret") {
    return jsonResponse(
      { ok: false, error: "Invalid purpose; expected 'point' or 'cache_secret'" },
      400,
    );
  }

  const bucket = purpose === "cache_secret" ? "cache-secrets-media" : "point-photos";

  // 5. Extract, Validate, Strip EXIF/GPS/XMP, and Re-Check Sizes BEFORE touching quota/DB!
  const fullEntry = formData.get("full");
  if (!(fullEntry instanceof File) || fullEntry.size === 0) {
    return jsonResponse({ ok: false, error: "Required 'full' image file is missing" }, 400);
  }
  if (fullEntry.size > MAX_FULL_BYTES) {
    return jsonResponse(
      { ok: false, error: "Full image exceeds 2 MB size limit" },
      413,
    );
  }

  let fullStripped: StrippedImage;
  try {
    const rawFull = new Uint8Array(await fullEntry.arrayBuffer());
    fullStripped = stripImageMetadata(rawFull);
  } catch (err) {
    if (err instanceof ImageValidationError) {
      return jsonResponse({ ok: false, error: err.message }, err.status);
    }
    return jsonResponse({ ok: false, error: "Failed to process full image" }, 400);
  }

  // Post-strip size re-check (e.g. odd WebP +1 padding byte edge case)
  if (fullStripped.bytes.byteLength > MAX_FULL_BYTES) {
    return jsonResponse(
      { ok: false, error: "Processed full image exceeds 2 MB size limit" },
      413,
    );
  }

  const thumbEntry = formData.get("thumb");
  let thumbStripped: StrippedImage | null = null;
  if (thumbEntry !== null) {
    if (!(thumbEntry instanceof File)) {
      return jsonResponse({ ok: false, error: "'thumb' must be a file" }, 400);
    }
    if (thumbEntry.size > 0) {
      if (thumbEntry.size > MAX_THUMB_BYTES) {
        return jsonResponse(
          { ok: false, error: "Thumbnail image exceeds 400 KB size limit" },
          413,
        );
      }
      try {
        const rawThumb = new Uint8Array(await thumbEntry.arrayBuffer());
        thumbStripped = stripImageMetadata(rawThumb);
      } catch (err) {
        if (err instanceof ImageValidationError) {
          return jsonResponse(
            { ok: false, error: `Thumbnail error: ${err.message}` },
            err.status,
          );
        }
        return jsonResponse({ ok: false, error: "Failed to process thumbnail image" }, 400);
      }

      if (thumbStripped.bytes.byteLength > MAX_THUMB_BYTES) {
        return jsonResponse(
          { ok: false, error: "Processed thumbnail image exceeds 400 KB size limit" },
          413,
        );
      }
    }
  }

  // 6. Generate Clean UUID Paths & Atomically Reserve Quota in DB (advisory xact lock!)
  const uploadUuid = crypto.randomUUID();
  const fullPath = `${userId}/${uploadUuid}_full.${fullStripped.ext}`;
  const thumbPath = thumbStripped
    ? `${userId}/${uploadUuid}_thumb.${thumbStripped.ext}`
    : fullPath;

  const reservedPaths = thumbStripped ? [fullPath, thumbPath] : [fullPath];

  const { data: reserveData, error: reserveError } = await adminClient.rpc(
    "reserve_media_upload_quota",
    {
      p_user_id: userId,
      p_bucket: bucket,
      p_full_path: fullPath,
      p_full_mime: fullStripped.mimeType,
      p_full_size: fullStripped.bytes.byteLength,
      p_thumb_path: thumbStripped ? thumbPath : null,
      p_thumb_mime: thumbStripped ? thumbStripped.mimeType : null,
      p_thumb_size: thumbStripped ? thumbStripped.bytes.byteLength : null,
    },
  );

  if (reserveError || !reserveData) {
    console.error("upload-photo: quota reservation RPC failed", reserveError?.message);
    return jsonResponse({ ok: false, error: "Failed to reserve upload quota" }, 500);
  }

  const reservation = reserveData as QuotaReservationResult;
  if (!reservation.ok) {
    return jsonResponse(
      { ok: false, error: reservation.error ?? "Upload not permitted" },
      reservation.status ?? 403,
    );
  }

  // 7. Upload Stripped Binaries to Storage with Full Rollback (Storage + Reserved DB Rows)
  const uploadedPaths: string[] = [];

  const rollbackAll = async (): Promise<void> => {
    if (uploadedPaths.length > 0) {
      const { error: rmError } = await adminClient.storage
        .from(bucket)
        .remove(uploadedPaths);
      if (rmError) {
        console.error("upload-photo: storage rollback failed", {
          bucket,
          uploadedPaths,
          error: rmError.message,
        });
      }
    }

    const { error: dbDelError } = await adminClient
      .from("media_uploads")
      .delete()
      .eq("user_id", userId)
      .in("object_path", reservedPaths);
    if (dbDelError) {
      console.error("upload-photo: media_uploads rollback failed", {
        userId,
        reservedPaths,
        error: dbDelError.message,
      });
    }
  };

  const { error: fullUploadError } = await adminClient.storage
    .from(bucket)
    .upload(fullPath, fullStripped.bytes, {
      contentType: fullStripped.mimeType,
      cacheControl: "31536000",
      upsert: false,
    });

  if (fullUploadError) {
    console.error("upload-photo: full upload failed", fullUploadError.message);
    await rollbackAll();
    return jsonResponse({ ok: false, error: "Failed to upload image" }, 500);
  }
  uploadedPaths.push(fullPath);

  if (thumbStripped) {
    const { error: thumbUploadError } = await adminClient.storage
      .from(bucket)
      .upload(thumbPath, thumbStripped.bytes, {
        contentType: thumbStripped.mimeType,
        cacheControl: "31536000",
        upsert: false,
      });

    if (thumbUploadError) {
      console.error("upload-photo: thumb upload failed", thumbUploadError.message);
      await rollbackAll();
      return jsonResponse({ ok: false, error: "Failed to upload thumbnail" }, 500);
    }
    uploadedPaths.push(thumbPath);
  }

  // 8. Build Response (NEVER return public URLs for private cache-secrets-media!)
  let publicFullUrl: string | null = null;
  let publicThumbUrl: string | null = null;

  if (bucket === "point-photos") {
    publicFullUrl = adminClient.storage
      .from(bucket)
      .getPublicUrl(fullPath).data.publicUrl;
    publicThumbUrl = adminClient.storage
      .from(bucket)
      .getPublicUrl(thumbPath).data.publicUrl;
  }

  return jsonResponse({
    ok: true,
    bucket,
    full_path: fullPath,
    thumb_path: thumbPath,
    public_full_url: publicFullUrl,
    public_thumb_url: publicThumbUrl,
  });
}

Deno.serve(async (req: Request): Promise<Response> => {
  try {
    return await handleRequest(req);
  } catch (err) {
    console.error("upload-photo: unhandled exception", err instanceof Error ? err.name : "unknown");
    return jsonResponse({ ok: false, error: "Internal server error" }, 500);
  }
});
