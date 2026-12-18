// ============================================================================
// Edge Function: telegram-bot
// App: «Бананада» (от «Восьмой чаши») - Stage 5 (Hardened)
//
// Security invariants:
//   - Constant-time SHA-256 verification of X-Telegram-Bot-Api-Secret-Token.
//   - Strict private-chat-only enforcement (chat.type === "private" && chat.id === from.id)
//     so exact cache coordinates & container photos NEVER leak into group chats.
//   - Bounded JSON body reader (32 KB cap).
//   - Fail-closed moderator/admin checks on every DB query/error.
//   - Atomic consume_telegram_link_token() RPC (zero TOCTOU).
//   - Strict state checks (only pending/emergency caches and open reports can be mutated).
// ============================================================================

import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2.49.9";
import {
  BoundedJsonError,
  buildCacheModerationMessage,
  callTelegramApi,
  escapeHtml,
  parsePostgisPoint,
  randomSixDigitCode,
  readBoundedJson,
  sendTelegramMessage,
  sendTelegramPhoto,
  sha256Hex,
  timingSafeEqualSecret,
} from "../_shared/telegram.ts";

interface TelegramUser {
  id: number;
  first_name?: string;
  last_name?: string;
  username?: string;
}

interface TelegramMessage {
  message_id: number;
  from?: TelegramUser;
  chat: { id: number; type: string };
  text?: string;
  caption?: string;
}

interface TelegramCallbackQuery {
  id: string;
  from: TelegramUser;
  message?: TelegramMessage;
  data?: string;
}

interface TelegramUpdate {
  update_id?: number;
  message?: TelegramMessage;
  callback_query?: TelegramCallbackQuery;
}

interface LinkedAccount {
  userId: string;
  displayName: string;
  trustLevel: string;
  isBanned: boolean;
}

const UUID_REGEX =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/**
 * Resolves a Telegram user ID strictly fail-closed on any DB error.
 */
async function resolveLinkedAccount(
  admin: SupabaseClient,
  telegramUserId: number,
): Promise<LinkedAccount | null> {
  const { data: account, error: accErr } = await admin
    .from("private_accounts")
    .select("id")
    .eq("telegram_user_id", telegramUserId)
    .maybeSingle();

  if (accErr || !account?.id) return null;

  const [profileRes, flagsRes] = await Promise.all([
    admin
      .from("public_profiles")
      .select("display_name, trust_level")
      .eq("id", account.id)
      .maybeSingle(),
    admin
      .from("user_moderation_flags")
      .select("is_banned")
      .eq("user_id", account.id)
      .maybeSingle(),
  ]);

  if (profileRes.error || flagsRes.error || !profileRes.data) {
    return null;
  }
  return {
    userId: account.id as string,
    displayName: (profileRes.data.display_name as string) ?? "Участник",
    trustLevel: (profileRes.data.trust_level as string) ?? "newcomer",
    isBanned: flagsRes.data?.is_banned === true,
  };
}

async function notifyAuthorInTelegram(
  admin: SupabaseClient,
  botToken: string,
  authorId: string | null | undefined,
  htmlText: string,
): Promise<void> {
  if (!authorId) return;
  const { data, error } = await admin
    .from("private_accounts")
    .select("telegram_user_id")
    .eq("id", authorId)
    .maybeSingle();

  if (error) return;
  const tgId = data?.telegram_user_id as number | null | undefined;
  if (tgId && tgId > 0) {
    await sendTelegramMessage(botToken, tgId, htmlText);
  }
}

async function updateMessageResult(
  botToken: string,
  msg: TelegramMessage | undefined,
  statusLine: string,
): Promise<void> {
  if (!msg) return;
  const hasCaption = typeof msg.caption === "string" && msg.caption.length > 0;
  const rawBase = hasCaption ? msg.caption! : msg.text ?? "";
  // Truncate plain base BEFORE escaping HTML so tags are never split
  const maxPlainBase = hasCaption ? 700 : 3200;
  const safeBase =
    rawBase.length > maxPlainBase ? `${rawBase.slice(0, maxPlainBase)}…` : rawBase;
  const updatedText = `${escapeHtml(safeBase)}\n\n${statusLine}`;

  if (hasCaption) {
    await callTelegramApi(botToken, "editMessageCaption", {
      chat_id: msg.chat.id,
      message_id: msg.message_id,
      caption: updatedText,
      parse_mode: "HTML",
      reply_markup: { inline_keyboard: [] },
    });
  } else {
    await callTelegramApi(botToken, "editMessageText", {
      chat_id: msg.chat.id,
      message_id: msg.message_id,
      text: updatedText,
      parse_mode: "HTML",
      disable_web_page_preview: true,
      reply_markup: { inline_keyboard: [] },
    });
  }
}

async function handleAuthPrompt(
  admin: SupabaseClient,
  botToken: string,
  chatId: number,
  token: string,
): Promise<void> {
  const normalized = token.trim().toLowerCase();
  if (!/^auth_[a-f0-9]{32}$/.test(normalized)) {
    await sendTelegramMessage(
      botToken,
      chatId,
      "Ссылка для входа некорректна. Нажмите «Войти через Telegram» в приложении «Бананада» ещё раз.",
    );
    return;
  }

  // Verify the challenge exists and is still pending before showing confirmation buttons
  const { data: row, error } = await admin
    .from("auth_challenges")
    .select("status, expires_at")
    .eq("challenge_code", normalized)
    .maybeSingle();

  if (
    error ||
    !row ||
    row.status !== "pending" ||
    !row.expires_at ||
    Date.parse(row.expires_at as string) <= Date.now()
  ) {
    await sendTelegramMessage(
      botToken,
      chatId,
      "Ссылка для входа устарела или уже использована. Нажмите «Войти через Telegram» в приложении «Бананада» ещё раз.",
    );
    return;
  }

  const hexPart = normalized.slice(5);
  await sendTelegramMessage(
    botToken,
    chatId,
    "🔐 <b>Подтверждение входа в «Бананаду»</b>\n\n" +
      "Кто-то запросил вход в приложение по этому Telegram-аккаунту.\n" +
      "Если это действительно вы, нажмите кнопку ниже. Если вы не заходили в приложение, нажмите «Отмена».",
    {
      inline_keyboard: [
        [
          { text: "✅ Подтвердить вход", callback_data: `ac:${hexPart}` },
          { text: "❌ Отмена", callback_data: `ax:${hexPart}` },
        ],
      ],
    },
  );
}

async function handleAuthCallback(
  admin: SupabaseClient,
  botToken: string,
  cb: TelegramCallbackQuery,
  action: "ac" | "ax",
  hexPart: string,
  answer: (text: string, showAlert?: boolean) => Promise<unknown>,
): Promise<void> {
  const challengeCode = `auth_${hexPart}`;
  const msg = cb.message!;

  if (action === "ax") {
    await admin.rpc("cancel_telegram_auth_challenge", { p_code: challengeCode });
    await answer("Вход отменён.");
    await callTelegramApi(botToken, "editMessageText", {
      chat_id: msg.chat.id,
      message_id: msg.message_id,
      text: "❌ <b>Вход в «Бананаду» отменён.</b>\n\nЕсли это были не вы, ничего делать не нужно: ссылка аннулирована.",
      parse_mode: "HTML",
      reply_markup: { inline_keyboard: [] },
    });
    return;
  }

  const backupCode = randomSixDigitCode();
  const backupCodeHash = await sha256Hex(`${challengeCode}:${backupCode}`);
  const fullName = [cb.from.first_name, cb.from.last_name]
    .filter((part): part is string => typeof part === "string" && part.trim().length > 0)
    .join(" ")
    .trim();
  const displayName =
    fullName.length >= 2
      ? fullName.slice(0, 50)
      : (cb.from.username ? `@${cb.from.username}`.slice(0, 50) : "Чайный путник");

  const { data, error } = await admin.rpc("verify_telegram_auth_challenge", {
    p_code: challengeCode,
    p_telegram_user_id: cb.from.id,
    p_display_name: displayName,
    p_backup_code_hash: backupCodeHash,
  });

  if (error || !data || typeof data !== "object") {
    console.error("telegram-bot: verify_telegram_auth_challenge failed");
    await answer("Не удалось подтвердить вход. Попробуйте ещё раз.", true);
    return;
  }

  const status = (data as { status?: string }).status;
  if (status === "banned") {
    await answer("Аккаунт ограничен модератором.", true);
    await callTelegramApi(botToken, "editMessageText", {
      chat_id: msg.chat.id,
      message_id: msg.message_id,
      text: "⛔ <b>Вход недоступен:</b> аккаунт ограничен модератором.",
      parse_mode: "HTML",
      reply_markup: { inline_keyboard: [] },
    });
    return;
  }

  if (status !== "verified") {
    await answer("Ссылка устарела или уже использована.", true);
    await callTelegramApi(botToken, "editMessageText", {
      chat_id: msg.chat.id,
      message_id: msg.message_id,
      text: "⌛ Ссылка для входа устарела или уже использована. Запросите новую в «Бананаде».",
      parse_mode: "HTML",
      reply_markup: { inline_keyboard: [] },
    });
    return;
  }

  const resolvedName =
    (data as { display_name?: string }).display_name ?? displayName;
  await answer("Вход подтверждён! Возвращайтесь в приложение.");
  await callTelegramApi(botToken, "editMessageText", {
    chat_id: msg.chat.id,
    message_id: msg.message_id,
    text:
      `✅ <b>Вход в «Бананаду» подтверждён!</b>\n\n` +
      `Профиль: <b>${escapeHtml(resolvedName)}</b>\n` +
      `Вернитесь в приложение: вход выполнится автоматически.\n\n` +
      `Резервный код (если не сработало само): <code>${backupCode}</code>`,
    parse_mode: "HTML",
    reply_markup: { inline_keyboard: [] },
  });
}

async function handleLinkCommand(
  admin: SupabaseClient,
  botToken: string,
  chatId: number,
  telegramUserId: number,
  token: string,
): Promise<void> {
  if (!/^lnk_[a-f0-9]{32}$/i.test(token)) {
    await sendTelegramMessage(
      botToken,
      chatId,
      "Ссылка для привязки некорректна. Откройте «Бананаду» -> Профиль -> «Подключить Telegram» и попробуйте ещё раз.",
    );
    return;
  }

  const { data, error } = await admin.rpc("consume_telegram_link_token", {
    p_code: token,
    p_telegram_user_id: telegramUserId,
  });

  if (error || !data || typeof data !== "object") {
    console.error("telegram-bot: consume_telegram_link_token failed");
    await sendTelegramMessage(
      botToken,
      chatId,
      "Не удалось привязать аккаунт. Попробуйте запросить новую ссылку в приложении.",
    );
    return;
  }

  const status = (data as { status?: string }).status;
  if (status === "invalid_or_expired") {
    await sendTelegramMessage(
      botToken,
      chatId,
      "Ссылка устарела или уже использована. Запросите новую кнопку в профиле «Бананады».",
    );
    return;
  }
  if (status === "banned") {
    await sendTelegramMessage(
      botToken,
      chatId,
      "Привязка недоступна: аккаунт ограничен модератором.",
    );
    return;
  }
  if (status === "already_bound") {
    await sendTelegramMessage(
      botToken,
      chatId,
      "Этот Telegram уже привязан к другому аккаунту «Бананады». Сначала отключите его в профиле старого аккаунта.",
    );
    return;
  }

  const displayName = (data as { display_name?: string }).display_name ?? "Чайный путник";
  const trust = (data as { trust_level?: string }).trust_level ?? "newcomer";
  const isMod = trust === "keeper" || trust === "admin";

  if (isMod) {
    await sendTelegramMessage(
      botToken,
      chatId,
      `✅ <b>Telegram привязан к «Бананаде»!</b>\n\n` +
        `Аккаунт: <b>${escapeHtml(displayName)}</b> (права модератора).\n` +
        `Сюда будут приходить новые чайные тайники на проверку (с фото контейнера и кнопками) и экстренные сигналы.\n\n` +
        `Команда /queue показывает текущую очередь проверки.`,
    );
  } else {
    await sendTelegramMessage(
      botToken,
      chatId,
      `✅ <b>Telegram привязан к «Бананаде»!</b>\n\n` +
        `Привет, <b>${escapeHtml(displayName)}</b>! Теперь сюда будут приходить уведомления о проверке твоих тайников и новых находках.`,
    );
  }
}

async function handleQueueCommand(
  admin: SupabaseClient,
  botToken: string,
  supabaseUrl: string,
  chatId: number,
  account: LinkedAccount | null,
): Promise<void> {
  if (
    !account ||
    account.isBanned ||
    (account.trustLevel !== "keeper" && account.trustLevel !== "admin")
  ) {
    await sendTelegramMessage(
      botToken,
      chatId,
      "Команда /queue доступна только модераторам «Бананады».",
    );
    return;
  }

  const { data: caches, error: cachesErr } = await admin
    .from("tea_caches")
    .select(
      "point_id, cache_mode, cache_format, cache_status, radius_meters, is_surprise, public_content_desc, hint_text, shelf_venue_name, shelf_venue_address, shelf_hours, points!inner(title, description, author_id, is_deleted, visibility)",
    )
    .in("cache_status", ["pending_moderation", "emergency_hidden"])
    .eq("points.is_deleted", false)
    .neq("points.visibility", "private")
    .order("updated_at", { ascending: false })
    .limit(8);

  const { data: reports, error: reportsErr } = await admin
    .from("reports")
    .select("id, target_type, target_id, reason, details, is_emergency_suspicious, created_at")
    .eq("status", "open")
    .order("is_emergency_suspicious", { ascending: false })
    .order("created_at", { ascending: false })
    .limit(8);

  if (cachesErr || reportsErr) {
    await sendTelegramMessage(
      botToken,
      chatId,
      "Не удалось загрузить очередь модерации. Попробуйте через минуту.",
    );
    return;
  }

  const cacheList = caches ?? [];
  const reportList = reports ?? [];

  if (cacheList.length === 0 && reportList.length === 0) {
    await sendTelegramMessage(
      botToken,
      chatId,
      "🌿 Очередь модерации пуста: новых тайников и открытых жалоб нет.",
    );
    return;
  }

  await sendTelegramMessage(
    botToken,
    chatId,
    `📋 <b>Очередь модерации:</b> тайников на проверке ${cacheList.length}, открытых жалоб ${reportList.length}.`,
  );

  for (const row of cacheList) {
    const pointObj = Array.isArray(row.points) ? row.points[0] : row.points;
    const pointId = row.point_id as string;
    const authorId = pointObj?.author_id as string | undefined;

    const [{ data: author }, { data: secret }, { data: pubPhoto }] = await Promise.all([
      authorId
        ? admin.from("public_profiles").select("display_name, trust_level").eq("id", authorId).maybeSingle()
        : Promise.resolve({ data: null }),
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
      title: (pointObj?.title as string) ?? "Чайный тайник",
      authorName: (author?.display_name as string) ?? "Участник",
      authorTrust: (author?.trust_level as string) ?? "trusted",
      cacheMode: row.cache_mode as string,
      cacheFormat: row.cache_format as string,
      cacheStatus: row.cache_status as string,
      radiusMeters: (row.radius_meters as number) ?? 0,
      isSurprise: row.is_surprise === true,
      publicContentDesc: row.public_content_desc as string | null,
      hintText: row.hint_text as string | null,
      description: pointObj?.description as string | null,
      shelfVenueName: row.shelf_venue_name as string | null,
      shelfVenueAddress: row.shelf_venue_address as string | null,
      shelfHours: row.shelf_hours as string | null,
      exactLat: exactCoords?.lat,
      exactLng: exactCoords?.lng,
      hasSecretPhoto: Boolean(secretPath),
    });

    if (photoUrl) {
      await sendTelegramPhoto(botToken, chatId, photoUrl, html, replyMarkup);
    } else {
      await sendTelegramMessage(botToken, chatId, html, replyMarkup);
    }
  }

  for (const rep of reportList) {
    const isEmergency = rep.is_emergency_suspicious === true;
    const text =
      `${isEmergency ? "🚨 <b>Экстренный сигнал безопасности</b>" : "⚠️ <b>Жалоба сообщества</b>"}\n\n` +
      `<b>Причина:</b> ${escapeHtml((rep.reason as string) ?? "")}\n` +
      (rep.details ? `<b>Подробности:</b> ${escapeHtml((rep.details as string).slice(0, 400))}\n` : "") +
      `<b>Объект:</b> ${escapeHtml((rep.target_type as string) ?? "")} (<code>${rep.target_id}</code>)`;

    await sendTelegramMessage(botToken, chatId, text, {
      inline_keyboard: [
        [
          { text: "🛡️ Подтвердить скрытие", callback_data: `rh:${rep.id}` },
          { text: "♻️ Отклонить жалобу", callback_data: `rd:${rep.id}` },
        ],
      ],
    });
  }
}

async function handleCallback(
  admin: SupabaseClient,
  botToken: string,
  cb: TelegramCallbackQuery,
): Promise<void> {
  const answer = (text: string, showAlert = false) =>
    callTelegramApi(botToken, "answerCallbackQuery", {
      callback_query_id: cb.id,
      text,
      show_alert: showAlert,
    });

  // Strict private-chat-only enforcement (blocks group chat leaks / tampering)
  if (!cb.message || cb.message.chat.type !== "private" || cb.message.chat.id !== cb.from.id) {
    await answer("Действие доступно только в личном чате с ботом.", true);
    return;
  }

  const rawData = cb.data ?? "";
  const parts = rawData.split(":");
  if (parts.length !== 2) {
    await answer("Некорректная команда кнопки.", true);
    return;
  }
  const [action, targetId] = parts;

  // Explicit Telegram Login confirmation / cancellation (open to any user in private chat)
  if ((action === "ac" || action === "ax") && /^[a-f0-9]{32}$/.test(targetId)) {
    await handleAuthCallback(admin, botToken, cb, action, targetId, answer);
    return;
  }

  const account = await resolveLinkedAccount(admin, cb.from.id);
  if (
    !account ||
    account.isBanned ||
    (account.trustLevel !== "keeper" && account.trustLevel !== "admin")
  ) {
    await answer("Недостаточно прав для модерации.", true);
    return;
  }

  if (!UUID_REGEX.test(targetId)) {
    await answer("Некорректный идентификатор.", true);
    return;
  }

  const nowIso = new Date().toISOString();

  if (action === "ma" || action === "mr") {
    const approve = action === "ma";
    const { data: point, error: ptErr } = await admin
      .from("points")
      .select("id, title, author_id, point_type, is_deleted")
      .eq("id", targetId)
      .maybeSingle();

    if (ptErr || !point || point.point_type !== "cache" || point.is_deleted === true) {
      await answer("Тайник не найден или уже удалён.", true);
      return;
    }

    const { data: cache, error: cacheErr } = await admin
      .from("tea_caches")
      .select("cache_status")
      .eq("point_id", targetId)
      .maybeSingle();

    if (
      cacheErr ||
      !cache ||
      (cache.cache_status !== "pending_moderation" &&
        cache.cache_status !== "emergency_hidden")
    ) {
      await answer("Этот тайник уже был обработан ранее.", true);
      await updateMessageResult(botToken, cb.message, "ℹ️ <b>Уже обработано</b>");
      return;
    }

    const { error: updCacheErr } = await admin
      .from("tea_caches")
      .update({
        approved_by_moderator: approve,
        approved_by: approve ? account.userId : null,
        approved_at: approve ? nowIso : null,
        last_verified_at: approve ? nowIso : null,
        ...(approve ? { not_found_count: 0 } : {}),
        cache_status: approve ? "active" : "rejected",
        updated_at: nowIso,
      })
      .eq("point_id", targetId)
      .in("cache_status", ["pending_moderation", "emergency_hidden"]);

    const { error: updPointErr } = await admin
      .from("points")
      .update({ is_quarantined: !approve, updated_at: nowIso })
      .eq("id", targetId);

    if (updCacheErr || updPointErr) {
      await answer("Ошибка при сохранении решения. Попробуйте ещё раз.", true);
      return;
    }

    await answer(approve ? "Тайник одобрен и опубликован!" : "Тайник отклонён и скрыт.");
    await updateMessageResult(
      botToken,
      cb.message,
      approve
        ? `✅ <b>Одобрено</b> (${escapeHtml(account.displayName)})`
        : `❌ <b>Отклонено и скрыто</b> (${escapeHtml(account.displayName)})`,
    );

    await notifyAuthorInTelegram(
      admin,
      botToken,
      point.author_id as string | null,
      approve
        ? `✅ Твой чайный тайник «<b>${escapeHtml(point.title as string)}</b>» одобрен модератором и уже появился на карте «Бананады»!`
        : `❌ Чайный тайник «<b>${escapeHtml(point.title as string)}</b>» не прошёл проверку модератора и скрыт с карты.`,
    );
    return;
  }

  if (action === "mb") {
    if (account.trustLevel !== "admin") {
      await answer("Блокировать авторов может только администратор.", true);
      return;
    }

    const { data: point, error: ptErr } = await admin
      .from("points")
      .select("id, title, author_id, point_type, is_deleted")
      .eq("id", targetId)
      .maybeSingle();

    if (ptErr || !point || point.point_type !== "cache" || point.is_deleted === true) {
      await answer("Тайник не найден.", true);
      return;
    }

    const authorId = point.author_id as string | null;
    if (authorId && authorId !== account.userId) {
      const { data: authorProfile, error: authorErr } = await admin
        .from("public_profiles")
        .select("trust_level")
        .eq("id", authorId)
        .maybeSingle();

      // Fail-closed: only ban if profile was cleanly fetched AND is strictly non-admin
      if (!authorErr && authorProfile && authorProfile.trust_level !== "admin") {
        const { error: banErr } = await admin.from("user_moderation_flags").upsert({
          user_id: authorId,
          is_banned: true,
          ban_reason: "Заблокирован при модерации чайного тайника в Telegram",
          updated_by: account.userId,
          updated_at: nowIso,
        });
        if (banErr) {
          await answer("Ошибка при блокировке автора.", true);
          return;
        }
      }
    }

    const { error: updCacheErr } = await admin
      .from("tea_caches")
      .update({
        approved_by_moderator: false,
        cache_status: "rejected",
        updated_at: nowIso,
      })
      .eq("point_id", targetId);

    const { error: updPointErr } = await admin
      .from("points")
      .update({ is_quarantined: true, updated_at: nowIso })
      .eq("id", targetId);

    if (updCacheErr || updPointErr) {
      await answer("Ошибка при скрытии тайника.", true);
      return;
    }

    await answer("Автор заблокирован, тайник скрыт.");
    await updateMessageResult(
      botToken,
      cb.message,
      `🚫 <b>Автор заблокирован, тайник скрыт</b> (${escapeHtml(account.displayName)})`,
    );
    return;
  }

  if (action === "rd" || action === "rh") {
    const dismiss = action === "rd";
    const { data: report, error: repErr } = await admin
      .from("reports")
      .select("id, target_type, target_id, status")
      .eq("id", targetId)
      .maybeSingle();

    if (repErr || !report) {
      await answer("Жалоба не найдена.", true);
      return;
    }

    if (report.status !== "open") {
      await answer("Эта жалоба уже обработана ранее.", true);
      await updateMessageResult(botToken, cb.message, "ℹ️ <b>Жалоба уже закрыта</b>");
      return;
    }

    const { error: updRepErr } = await admin
      .from("reports")
      .update({
        status: dismiss ? "reviewed_dismissed" : "reviewed_valid",
        resolved_by: account.userId,
        resolved_at: nowIso,
      })
      .eq("target_type", report.target_type)
      .eq("target_id", report.target_id)
      .eq("status", "open");

    if (updRepErr) {
      await answer("Ошибка при обновлении жалобы.", true);
      return;
    }

    const targetType = report.target_type as string;
    if (targetType === "point") {
      await admin
        .from("points")
        .update({ is_quarantined: !dismiss, updated_at: nowIso })
        .eq("id", report.target_id)
        .neq("visibility", "private");

      const { data: cache } = await admin
        .from("tea_caches")
        .select("approved_by_moderator, cache_status")
        .eq("point_id", report.target_id)
        .maybeSingle();

      if (cache) {
        if (dismiss && cache.cache_status === "emergency_hidden") {
          await admin
            .from("tea_caches")
            .update({
              cache_status: cache.approved_by_moderator ? "active" : "pending_moderation",
              updated_at: nowIso,
            })
            .eq("point_id", report.target_id);
        } else if (!dismiss) {
          await admin
            .from("tea_caches")
            .update({
              approved_by_moderator: false,
              cache_status: "rejected",
              updated_at: nowIso,
            })
            .eq("point_id", report.target_id);
        }
      }
    } else if (targetType === "comment") {
      await admin
        .from("comments")
        .update({ is_quarantined: !dismiss, updated_at: nowIso })
        .eq("id", report.target_id);
    } else if (targetType === "photo") {
      await admin
        .from("point_photos")
        .update({ is_approved: dismiss, is_deleted: !dismiss })
        .eq("id", report.target_id);
    } else if (!dismiss) {
      const tableMap: Record<string, string> = {
        measurement: "spring_measurements",
        tea_review: "spring_tea_reviews",
        checkin: "spot_checkins",
        cache_find: "cache_finds",
      };
      const tableName = tableMap[targetType];
      if (tableName) {
        await admin.from(tableName).update({ is_deleted: true }).eq("id", report.target_id);
      }
    }

    await answer(dismiss ? "Жалоба отклонена, объект возвращён." : "Скрытие подтверждено.");
    await updateMessageResult(
      botToken,
      cb.message,
      dismiss
        ? `♻️ <b>Жалоба отклонена, объект возвращён</b> (${escapeHtml(account.displayName)})`
        : `🛡️ <b>Скрытие подтверждено</b> (${escapeHtml(account.displayName)})`,
    );
    return;
  }

  await answer("Неизвестное действие.", true);
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method !== "POST") {
    return new Response("Method not allowed", { status: 405 });
  }

  const webhookSecret = Deno.env.get("TELEGRAM_WEBHOOK_SECRET") ?? "";
  const providedSecret = req.headers.get("x-telegram-bot-api-secret-token") ?? "";
  if (!(await timingSafeEqualSecret(webhookSecret, providedSecret))) {
    return new Response("Unauthorized", { status: 401 });
  }

  const botToken = Deno.env.get("TELEGRAM_BOT_TOKEN");
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!botToken || !supabaseUrl || !serviceRoleKey) {
    console.error("telegram-bot: missing env secrets");
    return new Response("Server configuration error", { status: 500 });
  }

  let update: TelegramUpdate;
  try {
    update = (await readBoundedJson(req, 32 * 1024)) as TelegramUpdate;
  } catch (err) {
    if (err instanceof BoundedJsonError) {
      return new Response(err.message, { status: err.status });
    }
    return new Response("Invalid JSON", { status: 400 });
  }

  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  try {
    if (update.callback_query) {
      await handleCallback(admin, botToken, update.callback_query);
      return new Response("ok", { status: 200 });
    }

    const msg = update.message;
    // Strict private-chat-only enforcement: ignore group/channel messages completely
    if (
      msg?.text &&
      msg.from?.id &&
      msg.chat.type === "private" &&
      msg.chat.id === msg.from.id
    ) {
      const trimmed = msg.text.trim();
      const [rawCmd, rawArg] = trimmed.split(/\s+/);
      const cmd = (rawCmd ?? "").toLowerCase();
      const chatId = msg.chat.id;
      const fromId = msg.from.id;

      if (cmd === "/start") {
        const arg = (rawArg ?? "").trim();
        const argLower = arg.toLowerCase();
        if (argLower.startsWith("lnk_")) {
          await handleLinkCommand(admin, botToken, chatId, fromId, argLower);
          return new Response("ok", { status: 200 });
        }
        if (argLower.startsWith("auth_")) {
          await handleAuthPrompt(admin, botToken, chatId, argLower);
          return new Response("ok", { status: 200 });
        }

        const linked = await resolveLinkedAccount(admin, fromId);
        if (linked) {
          const isMod =
            !linked.isBanned &&
            (linked.trustLevel === "keeper" || linked.trustLevel === "admin");
          await sendTelegramMessage(
            botToken,
            chatId,
            isMod
              ? `🍃 Привет, <b>${escapeHtml(linked.displayName)}</b>! Бот модерации «Бананады» активен.\nНажми /queue чтобы проверить новые тайники и жалобы.`
              : `🍃 Привет, <b>${escapeHtml(linked.displayName)}</b>! Уведомления «Бананады» подключены к этому чату.`,
          );
        } else {
          await sendTelegramMessage(
            botToken,
            chatId,
            "🍃 Привет! Это бот чайной карты <b>«Бананада»</b> (от проекта «Восьмая чаша»).\n\n" +
              "Чтобы подключить уведомления и модерацию, открой приложение «Бананада» -> вкладка «Профиль» -> кнопка «Подключить Telegram».",
          );
        }
        return new Response("ok", { status: 200 });
      }

      if (cmd === "/queue") {
        const linked = await resolveLinkedAccount(admin, fromId);
        await handleQueueCommand(admin, botToken, supabaseUrl, chatId, linked);
        return new Response("ok", { status: 200 });
      }
    }

    return new Response("ok", { status: 200 });
  } catch (err) {
    console.error(
      "telegram-bot unhandled error:",
      err instanceof Error ? err.name : "UnknownError",
    );
    return new Response("ok", { status: 200 });
  }
});
