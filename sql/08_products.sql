-- 08. Товари й категорії.
-- Таблиця purchase_items читає публічний набір (масив items); дублікати прибрано тим самим правилом, що й у purchases.

CREATE OR REPLACE TABLE `portfolio-516415.ga4.purchase_items` AS
WITH p AS (
  SELECT user_pseudo_id,
         event_timestamp,
         PARSE_DATE('%Y%m%d', event_date) AS event_date,
         ecommerce.transaction_id AS transaction_id,
         items
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
    AND event_name = 'purchase'
),
d AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY transaction_id, user_pseudo_id
                            ORDER BY event_timestamp) AS rn
  FROM p
)
SELECT d.user_pseudo_id, d.event_date, d.transaction_id,
       i.item_name, i.item_category, i.price_in_usd, i.quantity, i.item_revenue_in_usd
FROM d, UNNEST(d.items) AS i
WHERE d.transaction_id IS NULL
   OR d.transaction_id IN ('', '(not set)')
   OR d.rn = 1;

-- Контроль. Очікувано: 15 072 рядки, 396 товарів, 22 категорії, 21 428 одиниць, $340 601
-- (виручка замовлень — $340 647, різниця $46).
SELECT COUNT(*) AS item_rows,
       COUNT(DISTINCT item_name) AS products,
       COUNT(DISTINCT item_category) AS categories,
       SUM(quantity) AS units,
       ROUND(SUM(item_revenue_in_usd)) AS item_revenue
FROM `portfolio-516415.ga4.purchase_items`;

-- Q8a. Категорії за виручкою.
-- Результат: Apparel $159 511 (46,8%), New 7,3%, Bags 6,7%; Uncategorized Items + (not set) = 6,9%.
SELECT
  COALESCE(NULLIF(item_category, ''), '(not set)') AS category,
  SUM(quantity) AS units,
  ROUND(SUM(item_revenue_in_usd)) AS revenue,
  ROUND(100 * SUM(item_revenue_in_usd) / SUM(SUM(item_revenue_in_usd)) OVER (), 1) AS revenue_share_pct,
  RANK() OVER (ORDER BY SUM(item_revenue_in_usd) DESC) AS rnk
FROM `portfolio-516415.ga4.purchase_items`
GROUP BY category
ORDER BY revenue DESC;

-- Q8b. Топ-10 товарів за виручкою.
-- avg_price рахується лише за одиницями з сумою.
-- Результат: №1 Google Zip Hoodie F/C — $13 152; топ-10 дають $79 485 (23% виручки).
SELECT item_name,
       ANY_VALUE(item_category) AS category,
       SUM(quantity) AS units,
       ROUND(SUM(item_revenue_in_usd)) AS revenue,
       ROUND(SAFE_DIVIDE(SUM(item_revenue_in_usd),
                         SUM(IF(item_revenue_in_usd > 0, quantity, 0))), 2) AS avg_price
FROM `portfolio-516415.ga4.purchase_items`
GROUP BY item_name
ORDER BY revenue DESC
LIMIT 10;
