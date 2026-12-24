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
