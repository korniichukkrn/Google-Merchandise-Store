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
