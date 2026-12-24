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
