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
