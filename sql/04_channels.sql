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
