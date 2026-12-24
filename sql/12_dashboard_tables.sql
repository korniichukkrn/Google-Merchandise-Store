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
