// Shared Telegram Bot API helpers for «Бананада» moderation & notifications.

export interface TelegramInlineButton {
  text: string;
  callback_data?: string;
  url?: string;
}

export interface TelegramReplyMarkup {
  inline_keyboard: TelegramInlineButton[][];
}

export class BoundedJsonError extends Error {
  readonly status: number;

  constructor(message: string, status: number) {
    super(message);
    this.name = "BoundedJsonError";
    this.status = status;
  }
}

export function escapeHtml(input: string): string {
  return input
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
}

function truncatePlain(input: string, maxLen: number): string {
  const clean = input.trim();
  if (clean.length <= maxLen) return clean;
  return `${clean.slice(0, Math.max(0, maxLen - 1))}…`;
}

/**
 * Returns lowercase hex SHA-256 digest of a UTF-8 string.
 */
export async function sha256Hex(input: string): Promise<string> {
  const buf = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(input),
  );
  return Array.from(new Uint8Array(buf))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

/**
 * Generates a cryptographically strong lowercase hex string of `byteLength` random bytes.
 */
export function randomHex(byteLength: number): string {
  const bytes = new Uint8Array(byteLength);
  crypto.getRandomValues(bytes);
  return Array.from(bytes)
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

/**
 * Generates an unbiased 6-digit numeric code (000000..999999) via rejection sampling.
 */
export function randomSixDigitCode(): string {
  const buf = new Uint32Array(1);
  // 4,294,000,000 is the largest multiple of 1,000,000 below 2^32
  const maxValid = 4294000000;
  while (true) {
    crypto.getRandomValues(buf);
    if (buf[0] < maxValid) {
      return String(buf[0] % 1000000).padStart(6, "0");
    }
  }
}

/**
 * Constant-time secret equality via SHA-256 digests (eliminates length side-channel).
 */
export async function timingSafeEqualSecret(
  expected: string,
  provided: string,
): Promise<boolean> {
  if (!expected || !provided) return false;
  const enc = new TextEncoder();
  const [aBuf, bBuf] = await Promise.all([
    crypto.subtle.digest("SHA-256", enc.encode(expected)),
    crypto.subtle.digest("SHA-256", enc.encode(provided)),
  ]);
  const a = new Uint8Array(aBuf);
  const b = new Uint8Array(bBuf);
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff === 0;
}

/**
 * Reads and parses a JSON request body with strict Content-Length and streaming
 * byte limits to prevent OOM DoS on unauthenticated endpoints.
 */
export async function readBoundedJson(
  req: Request,
  maxBytes: number,
): Promise<Record<string, unknown>> {
  const cl = req.headers.get("content-length");
  if (cl !== null) {
    const trimmed = cl.trim();
    if (!/^\d+$/.test(trimmed)) {
      throw new BoundedJsonError("Invalid Content-Length", 400);
    }
    const parsed = Number(trimmed);
    if (!Number.isSafeInteger(parsed) || parsed > maxBytes) {
      throw new BoundedJsonError("Payload too large", 413);
    }
  }

  if (!req.body) {
    throw new BoundedJsonError("Empty request body", 400);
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
          await reader.cancel("Payload exceeds limit");
        } catch {
          // Ignore cancel error
        }
        throw new BoundedJsonError("Payload too large", 413);
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }

  if (total === 0) {
    throw new BoundedJsonError("Empty request body", 400);
  }

  const bytes = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }

  try {
    const parsed = JSON.parse(new TextDecoder().decode(bytes));
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      throw new BoundedJsonError("Expected JSON object", 400);
    }
    return parsed as Record<string, unknown>;
  } catch (err) {
    if (err instanceof BoundedJsonError) throw err;
    throw new BoundedJsonError("Invalid JSON body", 400);
  }
}

/**
 * Decodes a PostGIS Point returned by PostgREST (either GeoJSON `{coordinates:[lng,lat]}`
 * or hex EWKB/WKB string) into `{ lat, lng }`.
 */
export function parsePostgisPoint(
  raw: unknown,
): { lat: number; lng: number } | null {
  if (raw && typeof raw === "object" && "coordinates" in raw) {
    const coords = (raw as { coordinates?: unknown }).coordinates;
    if (Array.isArray(coords) && coords.length >= 2) {
      const lng = Number(coords[0]);
      const lat = Number(coords[1]);
      if (
        Number.isFinite(lat) &&
        Number.isFinite(lng) &&
        lat >= -90 &&
        lat <= 90 &&
        lng >= -180 &&
        lng <= 180
      ) {
        return { lat, lng };
      }
    }
    return null;
  }
  if (typeof raw !== "string") return null;
  const clean = raw.trim();
  if (clean.length < 42 || clean.length % 2 !== 0) return null;
  try {
    const bytes = new Uint8Array(clean.length / 2);
    for (let i = 0; i < bytes.length; i++) {
      bytes[i] = parseInt(clean.slice(i * 2, i * 2 + 2), 16);
    }
    const view = new DataView(bytes.buffer);
    const littleEndian = bytes[0] === 1;
    const geomType = view.getUint32(1, littleEndian);
    const hasSrid = (geomType & 0x20000000) !== 0;
    const baseType = geomType & 0x000000ff;
    if (baseType !== 1) return null;
    const offset = hasSrid ? 9 : 5;
    if (bytes.length < offset + 16) return null;
    const lng = view.getFloat64(offset, littleEndian);
    const lat = view.getFloat64(offset + 8, littleEndian);
    if (
      !Number.isFinite(lat) ||
      !Number.isFinite(lng) ||
      lat < -90 ||
      lat > 90 ||
      lng < -180 ||
      lng > 180
    ) {
      return null;
    }
    return { lat, lng };
  } catch {
    return null;
  }
}

export async function callTelegramApi(
  botToken: string,
  method: string,
  payload: Record<string, unknown>,
): Promise<{ ok: boolean; description?: string; result?: unknown }> {
  try {
    const res = await fetch(`https://api.telegram.org/bot${botToken}/${method}`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
      signal: AbortSignal.timeout(10_000),
    });
    const data = (await res.json()) as {
      ok?: boolean;
      description?: string;
      result?: unknown;
    };
    return {
      ok: Boolean(data.ok),
      description: data.description,
      result: data.result,
    };
  } catch (err) {
    // NEVER log err.message (may contain URL with botToken!)
    const kind = err instanceof Error ? err.name : "NetworkError";
    return { ok: false, description: kind };
  }
}

export async function sendTelegramMessage(
  botToken: string,
  chatId: number,
  htmlText: string,
  replyMarkup?: TelegramReplyMarkup,
): Promise<boolean> {
  const res = await callTelegramApi(botToken, "sendMessage", {
    chat_id: chatId,
    text: htmlText,
    parse_mode: "HTML",
    disable_web_page_preview: true,
    ...(replyMarkup ? { reply_markup: replyMarkup } : {}),
  });
  if (!res.ok) {
    console.error("telegram sendMessage failed:", res.description);
  }
  return res.ok;
}

export async function sendTelegramPhoto(
  botToken: string,
  chatId: number,
  photoUrl: string,
  htmlCaption: string,
  replyMarkup?: TelegramReplyMarkup,
): Promise<boolean> {
  const res = await callTelegramApi(botToken, "sendPhoto", {
    chat_id: chatId,
    photo: photoUrl,
    caption: htmlCaption,
    parse_mode: "HTML",
    ...(replyMarkup ? { reply_markup: replyMarkup } : {}),
  });
  if (!res.ok) {
    console.error("telegram sendPhoto failed:", res.description);
    return await sendTelegramMessage(botToken, chatId, htmlCaption, replyMarkup);
  }
  return true;
}

export function formatCacheModeLabel(mode: string | null | undefined): string {
  switch (mode) {
    case "one_time_gift":
      return "Разовый подарок";
    case "exchange":
      return "Обменный сундучок";
    default:
      return mode ?? "Тайник";
  }
}

export function formatCacheFormatLabel(format: string | null | undefined): string {
  switch (format) {
    case "exact_point":
      return "Точная точка и ориентир";
    case "radius_photo":
      return "Зона поиска и фото-ориентир";
    case "radius_riddle":
      return "Зона поиска и загадка";
    case "tea_shelf":
      return "Чайная полка у своих";
    default:
      return format ?? "Не указан";
  }
}

export function formatFindActionLabel(action: string | null | undefined): string {
  switch (action) {
    case "found_and_replenished":
      return "Нашёл и пополнил";
    case "found_and_kept":
      return "Нашёл и забрал подарок";
    case "found_empty":
      return "Нашёл пустым";
    case "not_found":
      return "Не удалось найти";
    default:
      return "Отметка о поиске";
  }
}

export interface CacheModerationCardInput {
  pointId: string;
  title: string;
  authorName: string;
  authorTrust: string;
  cacheMode: string;
  cacheFormat: string;
  cacheStatus: string;
  radiusMeters: number;
  isSurprise: boolean;
  publicContentDesc?: string | null;
  hintText?: string | null;
  description?: string | null;
  shelfVenueName?: string | null;
  shelfVenueAddress?: string | null;
  shelfHours?: string | null;
  exactLat?: number | null;
  exactLng?: number | null;
  displayLat?: number | null;
  displayLng?: number | null;
  hasSecretPhoto: boolean;
}

/**
 * Builds an HTML-safe Telegram moderation card guaranteed to stay well within
 * Telegram's 1024-char photo caption limit without ever splitting HTML tags.
 */
export function buildCacheModerationMessage(
  item: CacheModerationCardInput,
): { html: string; replyMarkup: TelegramReplyMarkup } {
  const header =
    item.cacheStatus === "emergency_hidden"
      ? "🚨 <b>Тайник скрыт по тревоге</b>"
      : "🎁 <b>Новый чайный тайник на модерацию</b>";

  const lat = item.exactLat ?? item.displayLat;
  const lng = item.exactLng ?? item.displayLng;

  const lines: string[] = [
    header,
    "",
    `<b>Название:</b> ${escapeHtml(truncatePlain(item.title, 100))}`,
    `<b>Автор:</b> ${escapeHtml(truncatePlain(item.authorName, 50))} (${escapeHtml(item.authorTrust)})`,
    `<b>Режим:</b> ${escapeHtml(formatCacheModeLabel(item.cacheMode))}`,
    `<b>Формат:</b> ${escapeHtml(formatCacheFormatLabel(item.cacheFormat))}${
      item.radiusMeters > 0 ? ` (радиус ${item.radiusMeters} м)` : ""
    }`,
  ];

  // Exact coordinates placed near top so they are never truncated
  if (lat !== null && lat !== undefined && lng !== null && lng !== undefined) {
    lines.push(
      `<b>Точные коорд. (модератору):</b> <code>${lat.toFixed(5)}, ${lng.toFixed(5)}</code>`,
    );
  }

  lines.push(
    `<b>Содержимое:</b> ${
      item.isSurprise
        ? "Сюрприз (фото контейнера приложено)"
        : escapeHtml(truncatePlain(item.publicContentDesc ?? "Не указано", 140))
    }`,
  );

  if (item.hintText && item.hintText.trim().length > 0) {
    lines.push(`<b>Ориентир:</b> ${escapeHtml(truncatePlain(item.hintText, 140))}`);
  }
  if (item.shelfVenueName && item.shelfVenueName.trim().length > 0) {
    const venue = truncatePlain(
      item.shelfVenueAddress
        ? `${item.shelfVenueName}, ${item.shelfVenueAddress}`
        : item.shelfVenueName,
      100,
    );
    lines.push(`<b>Чайная полка:</b> ${escapeHtml(venue)}`);
  }
  if (item.shelfHours && item.shelfHours.trim().length > 0) {
    lines.push(`<b>Часы:</b> ${escapeHtml(truncatePlain(item.shelfHours, 60))}`);
  }
  if (item.description && item.description.trim().length > 0) {
    lines.push(`<b>Заметка:</b> ${escapeHtml(truncatePlain(item.description, 100))}`);
  }
  if (!item.hasSecretPhoto && item.isSurprise) {
    lines.push("⚠️ Секретное фото содержимого отсутствует.");
  }

  const keyboard: TelegramInlineButton[][] = [
    [
      { text: "✅ Одобрить", callback_data: `ma:${item.pointId}` },
      { text: "❌ Отклонить", callback_data: `mr:${item.pointId}` },
    ],
    [{ text: "🚫 Скрыть и забанить автора", callback_data: `mb:${item.pointId}` }],
  ];

  if (lat !== null && lat !== undefined && lng !== null && lng !== undefined) {
    keyboard.push([
      {
        text: "📍 Яндекс Карты",
        url: `https://yandex.ru/maps/?pt=${lng.toFixed(6)},${lat.toFixed(6)}&z=17&l=map`,
      },
      {
        text: "🗺️ Google Карты",
        url: `https://maps.google.com/?q=${lat.toFixed(6)},${lng.toFixed(6)}`,
      },
    ]);
  }

  return {
    html: lines.join("\n"),
    replyMarkup: { inline_keyboard: keyboard },
  };
}
