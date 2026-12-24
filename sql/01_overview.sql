-- 01. Огляд набору: які події й ключі event_params є в даних.
-- Запити читають публічний набір напряму.

-- Q1a. Які події є в наборі і скільки їх.
-- Результат: 17 типів подій, разом 4 295 584. Є всі кроки воронки
-- (view_item, add_to_cart, begin_checkout, add_shipping_info, add_payment_info, purchase).
-- view_item_list — лише 71 подія при 31 007 select_item, тому в аналізі не використовується.
SELECT event_name, COUNT(*) AS events
FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
GROUP BY event_name
ORDER BY events DESC;

-- Q1b. Які ключі є в event_params.
-- Результат: ga_session_id є в усіх 4 295 584 подіях;
-- transaction_id — у 5 242 подіях (покупок 5 692).
SELECT ep.key, COUNT(*) AS n
FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`,
     UNNEST(event_params) AS ep
GROUP BY ep.key
ORDER BY n DESC;
