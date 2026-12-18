# Схема базы данных PostgreSQL + PostGIS + Supabase RLS — «Бананада» (от «Восьмой чаши»)

Документ описывает модульную схему БД (7 миграций), инварианты безопасности, триггеры самомодерации и RPC-функции для мобильного приложения **«Бананада»** (`ru.eightcup.bananada`), включая все исправления по итогам независимого Security Audit (v2 — готово к повторному аудиту).

---

## 1. Структура миграций (`supabase/migrations/`)

| № | Файл миграции | Содержимое |
| :- | :--- | :--- |
| 1 | `20261217202555_extensions_and_enums.sql` | Схемы `extensions` (Hosted-Supabase-безопасный `GRANT` с обработкой `insufficient_privilege`) и неэкспонируемая `private`; расширения `postgis`, `pg_trgm`, `pgcrypto`; все `ENUM`-типы (вкл. все 9 категорий чая из ТЗ + `other`), домены (`ppm_value`, `ph_value`, `semver_text`), `private.set_updated_at()` и детектор ссылок/обфускации `private.contains_link_or_obfuscation()`. |
| 2 | `20261217202619_profiles_and_moderation_flags.sql` | `GRANT USAGE ON SCHEMA private TO anon, authenticated`; разделение `public_profiles`, `private_accounts` и полностью закрытой `user_moderation_flags`; узкие `SECURITY DEFINER` хелперы идентичности (`current_user_trust_level`, `is_current_user_banned/admin/moderator/trusted_or_above`, `is_author_publicly_visible`); нормализация email (`+alias` / точки Gmail); триггеры `auth.users` с корректной обрезкой `btrim(left(btrim(...), 50))`. |
| 3 | `20261217202654_points_spots_and_springs.sql` | `points` (GiST `location`, планарный GiST `(location::geometry)`, GIN `gin_trgm_ops` на `title`, partial-индекс для 25 м антидубля), `spot_details` (публичный не-карантинный `nearest_spring_id`), `spring_details`, `spring_measurements` (неизменяемые `ppm`/`ph` после `INSERT`, триггерный `is_outlier`), `spring_tea_reviews`, `spot_checkins` + view `spot_checkins_public` (`security_invoker = true`). Все `guard_*` триггеры работают в `SECURITY INVOKER`; пересчёт метрик родников учитывает все валидные замеры (вкл. вкусовые без PPM/pH) и мгновенно синхронизируется по `INSERT`/`UPDATE` флагов модерации. |
| 4 | `20261217202818_tea_caches_and_comments.sql` | `tea_caches` (запрещён прямой `INSERT` из клиента; неизменяемые `display_location`, `cache_format`, `radius_meters`, `is_surprise`; защита от bait-and-switch сбросом в `pending_moderation` при редактировании одобренного тайника в `tea_caches` или `points`), закрытая `tea_cache_secrets`, `cache_finds` (anti-DoS лимиты + пересчёт `not_found_count` на `INSERT` и `UPDATE OF is_deleted`), `comments`, `point_photos` (только автор/модератор для `cache`/`teahouse`). |
| 5 | `20261217202923_moderation_antispam_and_auth.sql` | Анти-Sybil `point_confirmations`; взвешенные `reports` (уникальность с учётом `is_emergency_suspicious`, partial-индекс `reports_anon_emergency_created_idx`, проверка существования и видимости цели + суточные лимиты, перевод отработанных жалоб в `auto_actioned`, иммунитет `verified_by_8cha`/`is_partner`); `media_uploads` + обязательная привязка `point_photos` к `'pending' -> 'attached'`; закрытая `auth_challenges`; `SECURITY INVOKER` триггер `enforce_newcomer_limits()` с узкими `SECURITY DEFINER` rate-limit хелперами. |
| 6 | `20261217203048_monetization_foundation_and_config.sql` | Singleton `app_config` (монетизация выключена в бете), `subscriptions`, `user_entitlements`, `partners` (ФЗ-38 `erid`, синхронизация `points.is_partner`/`partner_tier` вкл. смену `point_id`), `partner_redemptions` (анти-replay QR). |
| 7 | `20261217203122_rls_policies_and_rpcs.sql` | Колоночные least-privilege `GRANT`/`REVOKE` на все таблицы; `ENABLE ROW LEVEL SECURITY` на всех 23 таблицах (65 политик, разделённые `partners_select_anon`/`partners_select_authenticated`, `can_edit_point` на `spot_details`/`spring_details`, запрет `friends_only` и контроль `club_only` на `points`); 10 защищённых публичных RPC (все с `SET search_path = public, extensions, pg_temp` для `SECURITY DEFINER` и `GRANT EXECUTE ... TO ..., service_role`). |
| 8 | `20261218000100_storage_buckets_and_stage4_rpcs.sql` | P2-харденинг (`emergency_hidden` заморозка тайников; фото тайников от не-модераторов -> `is_approved = FALSE`; проверка ссылок на `spring_details.alert_note` и `spring_measurements.taste_tags`); атомарное потребление `private.consume_current_user_pending_media()` в `BEFORE INSERT` для `point_photos`, `spot_checkins`, `create_spot_checkin`, `cache_finds` и `create_tea_cache` (`cache-secrets-media`); `public.reserve_media_upload_quota()` (`service_role`, `pg_advisory_xact_lock`); Storage buckets `point-photos` (`public = TRUE`, БЕЗ `SELECT` политики на `storage.objects` против `.list()`!) и `cache-secrets-media` (`public = FALSE`); обновлённый `get_map_points()` (CTE `top_points` `LIMIT 1000` до `LEFT JOIN LATERAL`, `latest_ph`, `cover_thumb_path`); новые `get_point_detail()` и `create_spot_or_spring()`. |

---

## 2. Диаграмма связей (ER Diagram)

```mermaid
erDiagram
    AUTH_USERS ||--|| PUBLIC_PROFILES : "1:1 (trigger)"
    AUTH_USERS ||--|| PRIVATE_ACCOUNTS : "1:1 (PII owner-only)"
    AUTH_USERS ||--|| USER_MODERATION_FLAGS : "1:1 (LOCKED)"
    AUTH_USERS ||--o{ AUTH_CHALLENGES : "Telegram auth (LOCKED)"

    PUBLIC_PROFILES ||--|| USER_ENTITLEMENTS : "1:1 (free|club|founder)"
    PUBLIC_PROFILES ||--o{ SUBSCRIPTIONS : "billing ledger"
    SUBSCRIPTIONS |o--o{ USER_ENTITLEMENTS : "source_subscription"

    PUBLIC_PROFILES |o--o{ POINTS : "author (NULL for OSM)"
    POINTS ||--o| SPOT_DETAILS : "1:1 (type=spot)"
    POINTS |o--o{ SPOT_DETAILS : "nearest_spring_id"
    POINTS ||--o| SPRING_DETAILS : "1:1 (type=spring)"
    POINTS ||--o{ SPRING_MEASUREMENTS : "PPM / pH / taste"
    POINTS ||--o{ SPRING_TEA_REVIEWS : "9 tea categories"
    POINTS ||--o{ SPOT_CHECKINS : "date-only check-ins"

    POINTS ||--o| TEA_CACHES : "1:1 (type=cache)"
    TEA_CACHES ||--o| TEA_CACHE_SECRETS : "1:1 (LOCKED)"
    TEA_CACHES ||--o{ CACHE_FINDS : "finds & status FSM"

    POINTS ||--o{ COMMENTS : "plain-text UGC"
    POINTS ||--o{ POINT_PHOTOS : "WebP thumb + full"
    POINTS ||--o{ POINT_CONFIRMATIONS : "anti-Sybil trust"
    PUBLIC_PROFILES ||--o{ POINT_CONFIRMATIONS : "confirmer"

    PUBLIC_PROFILES |o--o{ REPORTS : "weighted reports"
    PUBLIC_PROFILES ||--o{ MEDIA_UPLOADS : "quota & orphan GC"

    POINTS ||--o| PARTNERS : "1:1 (type=teahouse)"
    PARTNERS ||--o{ PARTNER_REDEMPTIONS : "60s QR redemptions"
    PUBLIC_PROFILES ||--o{ PARTNER_REDEMPTIONS : "member"
```

---

## 3. Архитектура защиты данных и триггеров

### 3.1. Паттерн `SECURITY INVOKER` + узкие `SECURITY DEFINER` хелперы (защита от ложного `current_user`)
- Все 15 триггеров-гардов и лимитеров (`guard_*`, `prepare_report_write`, `enforce_newcomer_limits`, `trg_fn_points_cache_bait_switch_reset`) объявлены как **`SECURITY INVOKER`**, поэтому `current_user` внутри них всегда отражает реальную роль вызывающего (`authenticated` vs `postgres`/`service_role`).
- Привилегированные проверки (чтение `user_moderation_flags`, расчёт медианы выбросов, `pg_advisory_xact_lock` лимитов, проверка `media_uploads`, сброс статуса тайника) вынесены в узкие `SECURITY DEFINER` функции в неэкспонируемой схеме `private` с `SET search_path = public, extensions, pg_temp`, жёстко привязанные к `(SELECT auth.uid())` вызывающего.
- В качестве второго эшелона защиты (defense-in-depth) все изменяемые клиентские таблицы имеют **колоночные `GRANT INSERT (...)` и `GRANT UPDATE (...)`**, полностью исключающие системные и неизменяемые колонки (`id`, `author_id`, `point_id`, `editorial_status`, `is_partner`, `partner_tier`, `confirmations_count`, `is_outlier` на INSERT, `ppm`/`ph` на UPDATE, `action_type` на UPDATE, `display_location`/`is_surprise` на UPDATE и др.).

### 3.2. Полностью закрытые серверные таблицы (`REVOKE ALL FROM PUBLIC, anon, authenticated` + RLS без политик)
- `public.tea_cache_secrets` — `exact_location` радиусных тайников и `moderator_content_photo_path` сюрприз-тайников.
- `public.user_moderation_flags` — `is_shadowbanned`, `is_banned`, `ban_reason`.
- `public.auth_challenges` — коды входа через Telegram-бота и хэши резервных кодов.

### 3.3. Ключевые инварианты целостности и антиспама
- **Тайники (`tea_caches`):** создание всех 4 форматов выполняется **только** через атомарную RPC `public.create_tea_cache()` (прямой `INSERT` в `points` с `point_type = 'cache'` и в `tea_caches` заблокирован и в RLS, и в триггерах, и на уровне `GRANT`). При редактировании текстовых полей/видимости одобренного тайника автором статус автоматически сбрасывается в `pending_moderation` (защита от bait-and-switch).
- **Защита от DoS на `cache_finds`:** не более 1 записи на пару `(cache_id, finder_id)` за 24 ч; суточный лимит `newcomer <= 2`, `trusted <= 10`.
- **Неизменяемость `ppm`/`ph` и `is_outlier`:** клиент не может передать `is_outlier` на `INSERT` (выставляется триггером по медиане) и не может менять `ppm`/`ph` через `UPDATE`.
- **Защита фото-конвейера (`point_photos` -> `media_uploads`):** обычный пользователь может прикрепить к `point_photos` только `full_path`, существующий в `media_uploads` у `(SELECT auth.uid())` в статусе `'pending'` (в `AFTER INSERT` переводится в `'attached'`). Добавлять фото к `cache` и `teahouse` могут только автор точки и модераторы.
- **Защита `reports`:** проверяется реальное существование и видимость `target_id` (не-удалённая, не-приватная цель); лимиты `newcomer <= 5/24ч`, `trusted <= 20/24ч`. При автокарантине (`SUM(weight) >= 3.0`) жалобы переходят в `'auto_actioned'`; `verified_by_8cha` и `is_partner` имеют иммунитет.
- **Защита контента новичков:** макс. 2 не-приватные точки / 24 ч (включая перевод `private -> public` и запрет обхода через `club_only`/`friends_only`), макс. 5 комментариев / 24 ч, запрет ссылок и обфускации (`[dot]`, `(.)`, `точка`, zero-width символы) в комментариях, публичных точках, замерах воды, чайных отзывах, чекинах и находках тайников.
- **Защита от удаления редакционных/партнёрских точек:** не-модератор не может удалить (`is_deleted = TRUE`) или перевести в `private` точку со статусом `verified_by_8cha` или `is_partner = TRUE`.
- **Анти-сталкинг на `spot_checkins`:** право `SELECT` на `created_at` отозвано у `anon`/`authenticated`; для удобного чтения и записи без `RETURNING * 42501` предусмотрены view `spot_checkins_public` и RPC `create_spot_checkin()`.

---

## 4. Публичные RPC-функции (`public.*`)

Все `SECURITY DEFINER` RPC имеют фиксированный `SET search_path = public, extensions, pg_temp`, `REVOKE ALL ... FROM PUBLIC`, `NaN`-безопасную валидацию координат и `GRANT EXECUTE ... TO ..., service_role`.

| Функция | Режим | Доступ | Назначение |
| :--- | :--- | :--- | :--- |
| `get_map_points(min_lng, min_lat, max_lng, max_lat, p_type, p_only_8cha, p_include_osm)` | `SECURITY DEFINER` | `anon`, `authenticated`, `service_role` | Высокопроизводительный viewport-запрос с `ST_MakeEnvelope` (поддерживает антимеридиан и 30 000+ родников OSM без N×4 RLS-оверхеда: 1 проверка роли/клуба + 1 `LEFT JOIN user_moderation_flags`), возвращает также `latest_ph` и `cover_thumb_path` (`LEFT JOIN LATERAL`), приоритизирует `verified_by_8cha` (`LIMIT 1000`). |
| `get_point_detail(p_point_id)` | `SECURITY DEFINER` | `anon`, `authenticated`, `service_role` | Единый запрос карточки точки (`point`, `spot_details`, `spring_details`, безопасный `tea_cache` без секретов, `photos`, `measurements`, `tea_reviews`, `checkins` строго без `created_at`, `comments`) с полной проверкой `is_point_visible_to_caller()` и изоляцией `shadowban`. |
| `create_spot_or_spring(...)` | `SECURITY INVOKER` | `authenticated`, `service_role` | Атомарное создание места (`spot`) или родника (`spring`) с деталями, опциональным первым замером воды и чайным отзывом и до 5 фото (`point_photos`), с `client_uuid`-идемпотентностью; все RLS, лимиты новичков и атомарное потребление `media_uploads` выполняются нативно. |
| `reserve_media_upload_quota(...)` | `SECURITY DEFINER` | `service_role` ONLY | Атомарное резервирование суточной квоты фото (`newcomer` <= 10/24ч, `trusted+` <= 40/24ч) под `pg_advisory_xact_lock`, проверка бана/роли и вставка `pending`-строк в `media_uploads` до загрузки в Storage. |
| `check_nearby_duplicate(p_lng, p_lat, p_type)` | `SECURITY INVOKER` | `authenticated`, `service_role` | Строго 25 м только по публичным активным `spot` или `spring` своей категории. Никогда не касается `cache`, `teahouse` и приватных точек. |
| `report_suspicious_cache(p_cache_id, p_details)` | `SECURITY DEFINER` | `anon`, `authenticated`, `service_role` | Экстренное скрытие видимого активного тайника: `is_banned -> 42501`; `is_shadowbanned ->` тихий no-op с `'hidden': true`; правый IP из `x-forwarded-for` (SHA-256); лимит `anon`/`newcomer` <= 1/24ч, `trusted+` <= 3/24ч; единый глобальный circuit breaker 10/ч для `anon`+`newcomer`. |
| `toggle_8cha_verified(p_point_id, p_verified)` | `SECURITY DEFINER` | `authenticated` (`admin`), `service_role` | Установка/снятие личного знака «Проверено Восьмой чашей» на не-приватной точке. |
| `promote_user_trust(p_target_user_id, p_new_level)` | `SECURITY DEFINER` | `authenticated` (`admin`/`keeper`), `service_role` | `admin` меняет уровни `newcomer`/`trusted`/`keeper` (`admin` выдаётся только через SQL/`service_role`); `keeper` повышает только `newcomer -> trusted`. |
| `create_tea_cache(...)` | `SECURITY DEFINER` | `authenticated` (`trusted+`), `service_role` | Единственный способ создания тайников (все 4 формата): одноразовый криптостойкий джиттер `display_location`, изоляция `exact_location` и `moderator_content_photo_path` в `tea_cache_secrets`, проверка `has_club_access()` для `club_only`, `client_uuid` идемпотентность. |
| `moderate_tea_cache(p_cache_id, p_approve)` | `SECURITY DEFINER` | `authenticated` (`keeper`/`admin`), `service_role` | Одобрение (`active`) или отклонение (`rejected`) тайника с премодерации / `emergency_hidden`. |
| `set_user_moderation_flags(p_target_user_id, ...)` | `SECURITY DEFINER` | `authenticated` (`admin`), `service_role` | Управление `is_shadowbanned` / `is_banned` из панели `S12` (триггер мгновенно пересчитывает кэш родников). |
| `create_spot_checkin(p_point_id, ...)` | `SECURITY DEFINER` | `authenticated`, `service_role` | Безопасное создание чекина с `client_uuid` идемпотентностью и возвратом только публичных полей (без `created_at` — устраняет `RETURNING * 42501`). |
| `soft_delete_own_record(p_table, p_id)` | `SECURITY DEFINER` | `authenticated`, `service_role` | Безопасный soft-delete по белому списку 7 таблиц с проверкой авторства/модератора и защитой `verified_by_8cha`/`is_partner`, без конфликта RLS `RETURNING *`. |

---

## 5. Операционный чек-лист перед деплоем

1. **Проверить `supabase db advisors` после `supabase db push`:** ожидается 0 предупреждений по `extension_in_public`, `function_search_path_mutable`, `rls_disabled_in_public`, `security_definer_view`.
2. **Неэкспонируемая схема `private`:** убедиться, что `api.schemas` в Supabase Dashboard / `config.jsonc` содержит только `["public", "graphql_public"]`.
3. **Обратный прокси (Stage 2 VPS):** настроить Nginx/Caddy на добавление реального IP клиента в правую часть `x-forwarded-for` / перезапись `x-real-ip` для корректной работы `report_suspicious_cache()`.
4. **Фоновые задачи (`pg_cron` / Edge Function):** периодически вызывать `private.mark_stale_tea_caches()` и удалять сиротские `media_uploads` (`status = 'pending'` старше 24 ч) из Storage.
5. **Storage RLS:** настроить политики `storage.objects` (включая `SELECT + INSERT + UPDATE` для upsert и полностью приватный bucket для фото содержимого сюрприз-тайников).
