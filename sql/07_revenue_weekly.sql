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
