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
