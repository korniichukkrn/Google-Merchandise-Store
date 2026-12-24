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
