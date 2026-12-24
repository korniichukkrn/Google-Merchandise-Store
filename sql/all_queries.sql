-- ============================================================
-- Файл: 00_events_flat.sql
-- ============================================================

-- 00. Робоча таблиця подій events_flat
-- Джерело: bigquery-public-data.ga4_obfuscated_sample_ecommerce, 01.11.2020–31.01.2021.
-- Перед запуском:
--   1) створи у своєму проєкті датасет ga4 з локацією US (там лежать публічні дані);
--   2) заміни portfolio-516415 на ID свого проєкту в усіх файлах.
-- Файли запускаються по черзі: 00 → 02 → решта.

CREATE OR REPLACE TABLE `portfolio-516415.ga4.events_flat` AS
SELECT
  PARSE_DATE('%Y%m%d', event_date) AS event_date,
  TIMESTAMP_MICROS(event_timestamp) AS event_ts,
  event_name,
  user_pseudo_id,
  (SELECT value.int_value FROM UNNEST(event_params) WHERE key = 'ga_session_id') AS session_id,
  traffic_source.medium AS first_medium,
  traffic_source.source AS first_source,
  device.category AS device,
  geo.country AS country,
  ecommerce.transaction_id,
  ecommerce.purchase_revenue_in_usd AS revenue_usd
FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131';

-- Контроль. Очікувано: 4 295 584 рядки, 270 154 користувачі, 92 дні.
SELECT COUNT(*) AS rows_total,
       COUNT(DISTINCT user_pseudo_id) AS users,
       COUNT(DISTINCT event_date) AS days
FROM `portfolio-516415.ga4.events_flat`;


-- ============================================================
-- Файл: 01_overview.sql
-- ============================================================

-- 01. Огляд набору: які події й ключі event_params є в даних.
-- Запити читають публічний набір напряму.

-- Q1a. Які події є в наборі і скільки їх.
-- Результат: 17 типів подій, разом 4 295 584. Є всі кроки воронки
-- (view_item, add_to_cart, begin_checkout, add_shipping_info, add_payment_info, purchase).
-- view_item_list — лише 71 подія при 31 007 select_item, тому в аналізі не використовується.
SELECT event_name, COUNT(*) AS events
FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
GROUP BY event_name
ORDER BY events DESC;

-- Q1b. Які ключі є в event_params.
-- Результат: ga_session_id є в усіх 4 295 584 подіях;
-- transaction_id — у 5 242 подіях (покупок 5 692).
SELECT ep.key, COUNT(*) AS n
FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`,
     UNNEST(event_params) AS ep
GROUP BY ep.key
ORDER BY n DESC;


-- ============================================================
-- Файл: 02_data_quality.sql
-- ============================================================

-- 02. Якість даних і робочі таблиці purchases та users.
-- Залежить від: 00_events_flat.sql.

-- Q2a. Покупки без номера замовлення і їхня виручка.
-- Результат: 5 692 покупки, 906 без номера (15,9%), виручка $362 165, з неї $31 817 без номера.
SELECT
  COUNT(*) AS purchases,
  COUNTIF(transaction_id IS NULL OR transaction_id IN ('', '(not set)')) AS no_txn,
  ROUND(100 * COUNTIF(transaction_id IS NULL OR transaction_id IN ('', '(not set)')) / COUNT(*), 1) AS no_txn_pct,
  ROUND(SUM(revenue_usd)) AS revenue_total,
  ROUND(SUM(IF(transaction_id IS NULL OR transaction_id IN ('', '(not set)'), revenue_usd, 0))) AS revenue_no_txn
FROM `portfolio-516415.ga4.events_flat`
WHERE event_name = 'purchase';

-- Q2b. Чи повторюються номери замовлень.
-- Результат: 326 номерів; один трапляється 4 рази, сім — по 3 рази, решта — по 2.
SELECT transaction_id, COUNT(*) AS n
FROM `portfolio-516415.ga4.events_flat`
WHERE event_name = 'purchase'
  AND transaction_id IS NOT NULL
  AND transaction_id NOT IN ('', '(not set)')
GROUP BY transaction_id
HAVING COUNT(*) > 1
ORDER BY n DESC;

-- Q2c. Скільки номерів повторюється і чи це та сама покупка.
-- Результат: 326 номерів, 335 зайвих подій; 311 — та сама покупка
-- (той самий користувач, дата і сума), 15 — різні користувачі; $22 148 зайвої виручки.
WITH d AS (
  SELECT transaction_id,
         COUNT(*) AS n,
         COUNT(DISTINCT user_pseudo_id) AS users,
         COUNT(DISTINCT event_date) AS dates,
         COUNT(DISTINCT revenue_usd) AS revenues,
         SUM(revenue_usd) - MAX(revenue_usd) AS extra_revenue
  FROM `portfolio-516415.ga4.events_flat`
  WHERE event_name = 'purchase'
    AND transaction_id IS NOT NULL
    AND transaction_id NOT IN ('', '(not set)')
  GROUP BY transaction_id
  HAVING COUNT(*) > 1
)
SELECT COUNT(*) AS dup_ids,
       SUM(n - 1) AS extra_events,
       COUNTIF(users = 1 AND dates = 1 AND revenues <= 1) AS same_purchase,
       COUNTIF(users > 1) AS different_users,
       ROUND(SUM(extra_revenue)) AS extra_revenue
FROM d;

-- Q2d. Чи збігаються два поля з номером замовлення.
-- Результат: 5 692 покупки; без ecommerce.transaction_id — 906, без ключа в event_params — 450;
-- однакові значення лише в 1 покупці. Використовуємо ecommerce.transaction_id.
WITH p AS (
  SELECT ecommerce.transaction_id AS ecom_id,
         (SELECT COALESCE(value.string_value, CAST(value.int_value AS STRING))
          FROM UNNEST(event_params) WHERE key = 'transaction_id') AS param_id
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE event_name = 'purchase'
)
SELECT COUNT(*) AS purchases,
       COUNTIF(ecom_id IS NULL OR ecom_id IN ('', '(not set)')) AS no_ecom_id,
       COUNTIF(param_id IS NULL OR param_id IN ('', '(not set)')) AS no_param_id,
       COUNTIF(ecom_id = param_id) AS same_id
FROM p;

-- Q2e. Значення ключових полів: топ-10 і заглушки (за користувачами).
-- Результат: у medium заглушки <Other> 18,9% і (data deleted) 6,7% користувачів;
-- країна (not set) — 0,8%; пристрій заповнений повністю.
-- Сума часток medium = 121,5%, тобто в частини людей кілька каналів (див. Q2f).
WITH v AS (
  SELECT 'medium' AS field, first_medium AS value, user_pseudo_id FROM `portfolio-516415.ga4.events_flat`
  UNION ALL
  SELECT 'source', first_source, user_pseudo_id FROM `portfolio-516415.ga4.events_flat`
  UNION ALL
  SELECT 'device', device, user_pseudo_id FROM `portfolio-516415.ga4.events_flat`
  UNION ALL
  SELECT 'country', country, user_pseudo_id FROM `portfolio-516415.ga4.events_flat`
),
c AS (
  SELECT field,
         COALESCE(NULLIF(value, ''), 'NULL або порожньо') AS val,
         COUNT(DISTINCT user_pseudo_id) AS users
  FROM v
  GROUP BY field, val
),
r AS (
  SELECT *, ROW_NUMBER() OVER (PARTITION BY field ORDER BY users DESC) AS rn
  FROM c
)
SELECT field, val, users,
       ROUND(100 * users / (SELECT COUNT(DISTINCT user_pseudo_id)
                            FROM `portfolio-516415.ga4.events_flat`), 1) AS users_pct
FROM r
WHERE rn <= 10
   OR val IN ('NULL або порожньо', '(not set)', '<Other>', '(data deleted)')
ORDER BY field, users DESC;

-- Q2f. Скільки різних каналів першого залучення має один користувач.
-- Результат: 1 канал — 228 990 (84,8%); 2–6 каналів — 41 164 (15,2%).
-- Тому канал людини беремо з її першої події (таблиця users).
WITH u AS (
  SELECT user_pseudo_id,
         COUNT(DISTINCT first_medium) AS mediums
  FROM `portfolio-516415.ga4.events_flat`
  GROUP BY user_pseudo_id
)
SELECT mediums,
       COUNT(*) AS users,
       ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS users_pct
FROM u
GROUP BY mediums
ORDER BY mediums;

-- Таблиця purchases: покупки без дублікатів.
-- Один запис на пару «номер замовлення + користувач»; покупки без номера лишаються всі.
CREATE OR REPLACE TABLE `portfolio-516415.ga4.purchases` AS
WITH p AS (
  SELECT *,
         transaction_id IS NULL OR transaction_id IN ('', '(not set)') AS no_txn
  FROM `portfolio-516415.ga4.events_flat`
  WHERE event_name = 'purchase'
)
SELECT * EXCEPT (rn)
FROM (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY transaction_id, user_pseudo_id ORDER BY event_ts) AS rn
  FROM p
)
WHERE no_txn OR rn = 1;

-- Контроль purchases. Очікувано: 5 372 замовлення, 906 без номера, $340 647.
SELECT COUNT(*) AS orders,
       COUNTIF(no_txn) AS orders_no_id,
       ROUND(SUM(revenue_usd)) AS revenue
FROM `portfolio-516415.ga4.purchases`;

-- Таблиця users: один рядок на користувача.
-- Канал, джерело, пристрій і країна — з першої події; при однаковому часі порядок визначає event_name.
-- paid_orders — замовлення з сумою більше 0 (для середнього чека).
CREATE OR REPLACE TABLE `portfolio-516415.ga4.users` AS
WITH first_event AS (
  SELECT * EXCEPT (rn)
  FROM (
    SELECT user_pseudo_id, event_date, first_medium, first_source, device, country,
           ROW_NUMBER() OVER (PARTITION BY user_pseudo_id
                              ORDER BY event_ts, event_name) AS rn
    FROM `portfolio-516415.ga4.events_flat`
  )
  WHERE rn = 1
),
buyers AS (
  SELECT user_pseudo_id,
         COUNT(*) AS orders,
         COUNTIF(revenue_usd > 0) AS paid_orders,
         SUM(revenue_usd) AS revenue_usd
  FROM `portfolio-516415.ga4.purchases`
  GROUP BY user_pseudo_id
)
SELECT user_pseudo_id,
       event_date AS first_date,
       first_medium AS medium,
       first_source AS source,
       device,
       country,
       IFNULL(orders, 0) AS orders,
       IFNULL(paid_orders, 0) AS paid_orders,
       IFNULL(revenue_usd, 0) AS revenue_usd
FROM first_event
LEFT JOIN buyers USING (user_pseudo_id);

-- Контроль users. Очікувано: 270 154 користувачі, 4 419 покупців, 5 372 замовлення, $340 647.
SELECT COUNT(*) AS users,
       COUNTIF(orders > 0) AS buyers,
       SUM(orders) AS orders,
       ROUND(SUM(revenue_usd)) AS revenue
FROM `portfolio-516415.ga4.users`;


-- ============================================================
-- Файл: 03_daily_traffic.sql
-- ============================================================

-- 03. Трафік за днями: користувачі, сесії, нові користувачі.
-- Залежить від: 00, 02.
-- Сесія = пара «користувач + номер сесії».
-- Перші дні листопада завищені за «новими»: дані починаються 01.11.2020 (обрізання вікна).
-- Результат: 92 рядки; найбільше користувачів 08.12.2020 — 6 689.

WITH daily AS (
  SELECT event_date,
         COUNT(DISTINCT user_pseudo_id) AS users,
         COUNT(DISTINCT CONCAT(user_pseudo_id, '-', CAST(session_id AS STRING))) AS sessions
  FROM `portfolio-516415.ga4.events_flat`
  GROUP BY event_date
),
new_users AS (
  SELECT first_date, COUNT(*) AS new_users
  FROM `portfolio-516415.ga4.users`
  GROUP BY first_date
)
SELECT d.event_date,
       FORMAT_DATE('%a', d.event_date) AS weekday,
       d.users,
       d.sessions,
       IFNULL(n.new_users, 0) AS new_users
FROM daily AS d
LEFT JOIN new_users AS n ON n.first_date = d.event_date
ORDER BY d.event_date;


-- ============================================================
-- Файл: 04_channels.sql
-- ============================================================

-- 04. Канали першого залучення: користувачі, покупці, конверсія, виручка.
-- Залежить від: 02 (таблиця users).
-- Середній чек — за замовленнями з сумою (paid_orders).
-- Результат: organic 101 742 / 1,53% / $67,1; direct 64 109 / 1,58% / $70,0;
-- Невідомо 50 001 / 1,78% / $69,1; referral 40 020 / 1,86% / $71,3; cpc 14 282 / 1,53% / $74,2.

SELECT
  CASE
    WHEN u.medium IS NULL OR u.medium IN ('', '<Other>', '(data deleted)') THEN 'Невідомо'
    WHEN u.medium = '(none)' THEN 'direct'
    ELSE u.medium
  END AS channel,
  COUNT(*) AS users,
  ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS users_share_pct,
  COUNTIF(u.orders > 0) AS buyers,
  ROUND(100 * SAFE_DIVIDE(COUNTIF(u.orders > 0), COUNT(*)), 2) AS conversion_pct,
  SUM(u.orders) AS orders,
  ROUND(SUM(u.revenue_usd)) AS revenue,
  ROUND(SAFE_DIVIDE(SUM(u.revenue_usd), SUM(u.paid_orders)), 1) AS aov
FROM `portfolio-516415.ga4.users` AS u
GROUP BY channel
ORDER BY users DESC;


-- ============================================================
-- Файл: 05_funnel.sql
-- ============================================================

-- 05. Воронка з 6 кроків (відкрита, за користувачами).
-- Залежить від: 00, 02.
-- Відкрита воронка: на кожному кроці враховано всіх, хто зробив цю дію, незалежно від попередніх кроків.

-- Q5. Воронка для всіх пристроїв.
-- Результат: 61 252 → 12 545 (20,5%) → 9 715 (77,4%) → 9 714 (100,0%) → 5 751 (59,2%) → 4 419 (76,8%);
-- від перегляду товару до покупки — 7,2%.
WITH steps AS (
  SELECT 1 AS step, 'view_item' AS event_name, 'Перегляд товару' AS step_name UNION ALL
  SELECT 2, 'add_to_cart', 'Кошик' UNION ALL
  SELECT 3, 'begin_checkout', 'Оформлення' UNION ALL
  SELECT 4, 'add_shipping_info', 'Доставка' UNION ALL
  SELECT 5, 'add_payment_info', 'Оплата' UNION ALL
  SELECT 6, 'purchase', 'Покупка'
),
counts AS (
  SELECT s.step, s.step_name,
         COUNT(DISTINCT e.user_pseudo_id) AS users
  FROM steps AS s
  LEFT JOIN `portfolio-516415.ga4.events_flat` AS e
    ON e.event_name = s.event_name
  GROUP BY s.step, s.step_name
)
SELECT step, step_name, users,
       ROUND(100 * SAFE_DIVIDE(users, LAG(users) OVER (ORDER BY step)), 1) AS from_prev_pct,
       ROUND(100 * SAFE_DIVIDE(users, FIRST_VALUE(users) OVER (ORDER BY step)), 1) AS from_first_pct
FROM counts
ORDER BY step;

-- Q5b. Воронка за пристроєм першого візиту.
-- Результат: на кожному кроці різниця між пристроями до 3 відсоткових пунктів;
-- сума покупців на кроці 6 = 4 419.
WITH steps AS (
  SELECT 1 AS step, 'view_item' AS event_name, 'Перегляд товару' AS step_name UNION ALL
  SELECT 2, 'add_to_cart', 'Кошик' UNION ALL
  SELECT 3, 'begin_checkout', 'Оформлення' UNION ALL
  SELECT 4, 'add_shipping_info', 'Доставка' UNION ALL
  SELECT 5, 'add_payment_info', 'Оплата' UNION ALL
  SELECT 6, 'purchase', 'Покупка'
),
counts AS (
  SELECT u.device, s.step, s.step_name,
         COUNT(DISTINCT e.user_pseudo_id) AS users
  FROM `portfolio-516415.ga4.events_flat` AS e
  JOIN steps AS s ON s.event_name = e.event_name
  JOIN `portfolio-516415.ga4.users` AS u ON u.user_pseudo_id = e.user_pseudo_id
  GROUP BY u.device, s.step, s.step_name
)
SELECT device, step, step_name, users,
       ROUND(100 * SAFE_DIVIDE(users, LAG(users) OVER (PARTITION BY device ORDER BY step)), 1) AS from_prev_pct,
       ROUND(100 * SAFE_DIVIDE(users, FIRST_VALUE(users) OVER (PARTITION BY device ORDER BY step)), 1) AS from_first_pct
FROM counts
ORDER BY device, step;


-- ============================================================
-- Файл: 06_devices.sql
-- ============================================================

-- 06. Пристрій першого візиту: користувачі, конверсія, середній чек.
-- Залежить від: 02 (таблиця users).
-- Результат: desktop 156 905 / 1,60% / $69,1; mobile 107 175 / 1,68% / $69,2; tablet 6 074 / 1,63% / $72,3.
-- Різниця між пристроями мала; чек планшета — лише 112 замовлень.

SELECT
  u.device,
  COUNT(*) AS users,
  ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS users_share_pct,
  COUNTIF(u.orders > 0) AS buyers,
  ROUND(100 * SAFE_DIVIDE(COUNTIF(u.orders > 0), COUNT(*)), 2) AS conversion_pct,
  SUM(u.orders) AS orders,
  ROUND(SUM(u.revenue_usd)) AS revenue,
  ROUND(SAFE_DIVIDE(SUM(u.revenue_usd), SUM(u.paid_orders)), 1) AS aov
FROM `portfolio-516415.ga4.users` AS u
GROUP BY u.device
ORDER BY users DESC;


-- ============================================================
-- Файл: 07_revenue_weekly.sql
-- ============================================================

-- 07. Тижні: користувачі, покупці, конверсія, замовлення, виручка.
-- Залежить від: 00, 02.

-- Q7. Тижнева динаміка (тиждень з понеділка).
-- Тижнева конверсія = покупці тижня ÷ користувачі того самого тижня; порівнюється лише між тижнями.
-- Перший «тиждень» (26.10) — лише 1 листопада; у тижні 25.01 виручка неповна (revenue_complete = false).
-- Результат: 4 тижні з 23.11 по 20.12 — $188 915 (55% виручки); пік — тиждень 07.12, $59 366.
WITH w_users AS (
  SELECT DATE_TRUNC(event_date, WEEK(MONDAY)) AS week,
         COUNT(DISTINCT event_date) AS days,
         COUNT(DISTINCT user_pseudo_id) AS users
  FROM `portfolio-516415.ga4.events_flat`
  GROUP BY week
),
w_orders AS (
  SELECT DATE_TRUNC(event_date, WEEK(MONDAY)) AS week,
         COUNT(DISTINCT user_pseudo_id) AS buyers,
         COUNT(*) AS orders,
         COUNTIF(revenue_usd > 0) AS paid_orders,
         SUM(revenue_usd) AS revenue
  FROM `portfolio-516415.ga4.purchases`
  GROUP BY week
)
SELECT u.week,
       u.days,
       u.users,
       o.buyers,
       ROUND(100 * SAFE_DIVIDE(o.buyers, u.users), 2) AS conversion_pct,
       o.orders,
       ROUND(o.revenue) AS revenue,
       ROUND(SAFE_DIVIDE(o.revenue, o.paid_orders), 1) AS aov,
       u.week < DATE '2021-01-25' AS revenue_complete
FROM w_users AS u
LEFT JOIN w_orders AS o ON o.week = u.week
ORDER BY u.week;

-- Q7b. Покупки без суми за тижнями.
-- Результат: NULL немає; сума 0 — у 450 замовленнях, з них 240 у тижні 25.01.
SELECT DATE_TRUNC(event_date, WEEK(MONDAY)) AS week,
       COUNT(*) AS orders,
       COUNTIF(revenue_usd IS NULL) AS revenue_null,
       COUNTIF(revenue_usd = 0) AS revenue_zero,
       ROUND(SUM(revenue_usd)) AS revenue
FROM `portfolio-516415.ga4.purchases`
GROUP BY week
ORDER BY week;

-- Q7c. Останні два тижні по днях: покупки без суми.
-- Результат: з 18 по 25.01.2021 нулів 4–13% на день; з 26.01 — від 60% до 100%.
SELECT event_date,
       COUNT(*) AS orders,
       COUNTIF(revenue_usd = 0) AS revenue_zero,
       ROUND(SUM(revenue_usd)) AS revenue
FROM `portfolio-516415.ga4.purchases`
WHERE event_date >= '2021-01-18'
GROUP BY event_date
ORDER BY event_date;


-- ============================================================
-- Файл: 08_products.sql
-- ============================================================

-- 08. Товари й категорії.
-- Таблиця purchase_items читає публічний набір (масив items); дублікати прибрано тим самим правилом, що й у purchases.

CREATE OR REPLACE TABLE `portfolio-516415.ga4.purchase_items` AS
WITH p AS (
  SELECT user_pseudo_id,
         event_timestamp,
         PARSE_DATE('%Y%m%d', event_date) AS event_date,
         ecommerce.transaction_id AS transaction_id,
         items
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
    AND event_name = 'purchase'
),
d AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY transaction_id, user_pseudo_id
                            ORDER BY event_timestamp) AS rn
  FROM p
)
SELECT d.user_pseudo_id, d.event_date, d.transaction_id,
       i.item_name, i.item_category, i.price_in_usd, i.quantity, i.item_revenue_in_usd
FROM d, UNNEST(d.items) AS i
WHERE d.transaction_id IS NULL
   OR d.transaction_id IN ('', '(not set)')
   OR d.rn = 1;

-- Контроль. Очікувано: 15 072 рядки, 396 товарів, 22 категорії, 21 428 одиниць, $340 601
-- (виручка замовлень — $340 647, різниця $46).
SELECT COUNT(*) AS item_rows,
       COUNT(DISTINCT item_name) AS products,
       COUNT(DISTINCT item_category) AS categories,
       SUM(quantity) AS units,
       ROUND(SUM(item_revenue_in_usd)) AS item_revenue
FROM `portfolio-516415.ga4.purchase_items`;

-- Q8a. Категорії за виручкою.
-- Результат: Apparel $159 511 (46,8%), New 7,3%, Bags 6,7%; Uncategorized Items + (not set) = 6,9%.
SELECT
  COALESCE(NULLIF(item_category, ''), '(not set)') AS category,
  SUM(quantity) AS units,
  ROUND(SUM(item_revenue_in_usd)) AS revenue,
  ROUND(100 * SUM(item_revenue_in_usd) / SUM(SUM(item_revenue_in_usd)) OVER (), 1) AS revenue_share_pct,
  RANK() OVER (ORDER BY SUM(item_revenue_in_usd) DESC) AS rnk
FROM `portfolio-516415.ga4.purchase_items`
GROUP BY category
ORDER BY revenue DESC;

-- Q8b. Топ-10 товарів за виручкою.
-- avg_price рахується лише за одиницями з сумою.
-- Результат: №1 Google Zip Hoodie F/C — $13 152; топ-10 дають $79 485 (23% виручки).
SELECT item_name,
       ANY_VALUE(item_category) AS category,
       SUM(quantity) AS units,
       ROUND(SUM(item_revenue_in_usd)) AS revenue,
       ROUND(SAFE_DIVIDE(SUM(item_revenue_in_usd),
                         SUM(IF(item_revenue_in_usd > 0, quantity, 0))), 2) AS avg_price
FROM `portfolio-516415.ga4.purchase_items`
GROUP BY item_name
ORDER BY revenue DESC
LIMIT 10;


-- ============================================================
-- Файл: 09_repeat_buyers.sql
-- ============================================================

-- 09. Повторні покупці.
-- Залежить від: 02 (таблиця users).
-- Частка повторних — нижня межа: за 3 місяці не всі встигли повернутися,
-- а покупки до листопада 2020 не видно. Частина покупок без номера може бути дублем.

-- Q9. Покупці за кількістю замовлень.
-- Результат: 1 замовлення — 3 871 (87,6%), $249 740 (73,3%);
-- 2 — 378 (8,6%), $52 009 (15,3%); 3+ — 170 (3,8%), 745 замовлень, $38 898 (11,4%).
SELECT
  CASE WHEN orders >= 3 THEN '3+' ELSE CAST(orders AS STRING) END AS orders_group,
  COUNT(*) AS buyers,
  ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS buyers_pct,
  SUM(orders) AS orders,
  ROUND(SUM(revenue_usd)) AS revenue,
  ROUND(100 * SUM(revenue_usd) / SUM(SUM(revenue_usd)) OVER (), 1) AS revenue_pct
FROM `portfolio-516415.ga4.users`
WHERE orders > 0
GROUP BY orders_group
ORDER BY orders_group;

-- Q9b. Хто зробив найбільше замовлень.
-- Результат: максимум 16 замовлень; топ-10 разом — 117 замовлень (2,2%);
-- у двох людей 14 і 12 замовлень, усі з сумою 0.
SELECT user_pseudo_id,
       orders,
       paid_orders,
       ROUND(revenue_usd) AS revenue
FROM `portfolio-516415.ga4.users`
ORDER BY orders DESC
LIMIT 10;


-- ============================================================
-- Файл: 11_geo.sql
-- ============================================================

-- 11. Країни з 2000+ користувачів: конверсія і середній чек.
-- Залежить від: 02 (таблиця users).
-- HAVING відсіює малі країни після групування: на кількох сотнях людей конверсія нестабільна.
-- Частка рахується через підзапит, бо віконна функція бачила б лише рядки після HAVING.
-- Результат: 21 рядок; США 118 493 / 1,64% / $70,4; Індія 25 367 / 1,60% / $72,8; Канада 20 268 / 1,75% / $76,9.

SELECT
  COALESCE(NULLIF(u.country, ''), '(not set)') AS country,
  COUNT(*) AS users,
  ROUND(100 * COUNT(*) / (SELECT COUNT(*) FROM `portfolio-516415.ga4.users`), 1) AS users_share_pct,
  COUNTIF(u.orders > 0) AS buyers,
  ROUND(100 * SAFE_DIVIDE(COUNTIF(u.orders > 0), COUNT(*)), 2) AS conversion_pct,
  ROUND(SUM(u.revenue_usd)) AS revenue,
  ROUND(SAFE_DIVIDE(SUM(u.revenue_usd), SUM(u.paid_orders)), 1) AS aov
FROM `portfolio-516415.ga4.users` AS u
GROUP BY country
HAVING COUNT(*) >= 2000
ORDER BY users DESC;


-- ============================================================
-- Файл: 12_dashboard_tables.sql
-- ============================================================

-- 12. Таблиці для дашборду в Looker Studio.
-- Залежить від: 00, 02, 08.
-- Таблиці вивантажуються в CSV (Save results → CSV) і завантажуються в Looker Studio через File Upload.

-- dash_daily: один рядок на день.
-- Користувачів за день не можна підсумовувати за період (людина, яка заходила 5 днів, порахується 5 разів).
CREATE OR REPLACE TABLE `portfolio-516415.ga4.dash_daily` AS
WITH traffic AS (
  SELECT event_date,
         COUNT(DISTINCT user_pseudo_id) AS users,
         COUNT(DISTINCT CONCAT(user_pseudo_id, '-', CAST(session_id AS STRING))) AS sessions
  FROM `portfolio-516415.ga4.events_flat`
  GROUP BY event_date
),
sales AS (
  SELECT event_date,
         COUNT(DISTINCT user_pseudo_id) AS buyers,
         COUNT(*) AS orders,
         COUNTIF(revenue_usd > 0) AS paid_orders,
         SUM(revenue_usd) AS revenue_usd
  FROM `portfolio-516415.ga4.purchases`
  GROUP BY event_date
)
SELECT t.event_date,
       t.users,
       t.sessions,
       IFNULL(s.buyers, 0) AS buyers,
       IFNULL(s.orders, 0) AS orders,
       IFNULL(s.paid_orders, 0) AS paid_orders,
       ROUND(IFNULL(s.revenue_usd, 0), 2) AS revenue_usd,
       t.event_date <= DATE '2021-01-25' AS revenue_complete
FROM traffic AS t
LEFT JOIN sales AS s ON s.event_date = t.event_date;

-- Контроль dash_daily. Очікувано: 92 дні, 5 372 замовлення, $340 647.
SELECT COUNT(*) AS days,
       SUM(orders) AS orders,
       ROUND(SUM(revenue_usd)) AS revenue
FROM `portfolio-516415.ga4.dash_daily`;

-- dash_segments: канал × пристрій × країна.
-- Кожна людина рівно в одній групі (атрибути першої події), тому користувачів тут підсумовувати можна.
CREATE OR REPLACE TABLE `portfolio-516415.ga4.dash_segments` AS
SELECT
  CASE
    WHEN medium IS NULL OR medium IN ('', '<Other>', '(data deleted)') THEN 'Невідомо'
    WHEN medium = '(none)' THEN 'direct'
    ELSE medium
  END AS channel,
  device,
  COALESCE(NULLIF(country, ''), '(not set)') AS country,
  COUNT(*) AS users,
  COUNTIF(orders > 0) AS buyers,
  COUNTIF(orders >= 2) AS repeat_buyers,
  SUM(orders) AS orders,
  SUM(paid_orders) AS paid_orders,
  ROUND(SUM(revenue_usd), 2) AS revenue_usd
FROM `portfolio-516415.ga4.users`
GROUP BY channel, device, country;

-- Контроль dash_segments. Очікувано: 1 415 рядків, 270 154 користувачі, 4 419 покупців,
-- 5 372 замовлення, $340 647.
SELECT COUNT(*) AS rows_total,
       SUM(users) AS users,
       SUM(buyers) AS buyers,
       SUM(orders) AS orders,
       ROUND(SUM(revenue_usd)) AS revenue
FROM `portfolio-516415.ga4.dash_segments`;

-- dash_funnel: воронка за пристроями плюс рядки «Усі пристрої».
-- Частки зберігаються дробом (0,205) для формату «Відсоток» у Looker Studio.
CREATE OR REPLACE TABLE `portfolio-516415.ga4.dash_funnel` AS
WITH steps AS (
  SELECT 1 AS step, 'view_item' AS event_name, 'Перегляд товару' AS step_name UNION ALL
  SELECT 2, 'add_to_cart', 'Кошик' UNION ALL
  SELECT 3, 'begin_checkout', 'Оформлення' UNION ALL
  SELECT 4, 'add_shipping_info', 'Доставка' UNION ALL
  SELECT 5, 'add_payment_info', 'Оплата' UNION ALL
  SELECT 6, 'purchase', 'Покупка'
),
by_device AS (
  SELECT u.device, s.step, s.step_name,
         COUNT(DISTINCT e.user_pseudo_id) AS users
  FROM `portfolio-516415.ga4.events_flat` AS e
  JOIN steps AS s ON s.event_name = e.event_name
  JOIN `portfolio-516415.ga4.users` AS u ON u.user_pseudo_id = e.user_pseudo_id
  GROUP BY u.device, s.step, s.step_name
),
all_devices AS (
  SELECT 'Усі пристрої' AS device, step, step_name, SUM(users) AS users
  FROM by_device
  GROUP BY step, step_name
),
f AS (
  SELECT * FROM by_device
  UNION ALL
  SELECT * FROM all_devices
)
SELECT device, step, step_name, users,
       ROUND(SAFE_DIVIDE(users, LAG(users) OVER (PARTITION BY device ORDER BY step)), 4) AS from_prev,
       ROUND(SAFE_DIVIDE(users, FIRST_VALUE(users) OVER (PARTITION BY device ORDER BY step)), 4) AS from_first
FROM f;

-- Контроль dash_funnel. Очікувано: 61 252, 12 545, 9 715, 9 714, 5 751, 4 419 (як у Q5).
SELECT step, step_name, users
FROM `portfolio-516415.ga4.dash_funnel`
WHERE device = 'Усі пристрої'
ORDER BY step;

-- dash_products: товар + категорія.
-- Групування за парою, щоб суми за категоріями збігалися з Q8a: 145 товарів записані в кількох категоріях.
CREATE OR REPLACE TABLE `portfolio-516415.ga4.dash_products` AS
SELECT item_name,
       COALESCE(NULLIF(item_category, ''), '(not set)') AS category,
       SUM(quantity) AS units,
       SUM(IF(item_revenue_in_usd > 0, quantity, 0)) AS paid_units,
       ROUND(SUM(item_revenue_in_usd), 2) AS revenue_usd
FROM `portfolio-516415.ga4.purchase_items`
GROUP BY item_name, category;

-- Контроль dash_products. Очікувано: 541 рядок, 21 428 одиниць, $340 601.
SELECT COUNT(*) AS rows_total,
       SUM(units) AS units,
       ROUND(SUM(revenue_usd)) AS revenue
FROM `portfolio-516415.ga4.dash_products`;

-- Вивантаження в CSV: запускати по одному, потім Save results → CSV (local file).
SELECT * FROM `portfolio-516415.ga4.dash_daily` ORDER BY event_date;
SELECT * FROM `portfolio-516415.ga4.dash_segments` ORDER BY users DESC;
SELECT * FROM `portfolio-516415.ga4.dash_funnel` ORDER BY device, step;
SELECT * FROM `portfolio-516415.ga4.dash_products` ORDER BY revenue_usd DESC;


