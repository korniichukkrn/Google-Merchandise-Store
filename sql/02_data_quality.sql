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
