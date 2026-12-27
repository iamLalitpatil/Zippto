-- STEP 2 (M3): the 12 questions. Standard SQL (tested in SQLite, with notes for MySQL, PostgreSQL and SQL Server at the end).
-- Tables: orders_raw (orders.csv as received), fact_orders, dim_customer, dim_store (from clean_output/).
-- Columns: post = 1 for orders on or after 28 Sep 2026, and part = 'night' (00:00-04:00 IST) or 'day'.

-- fact_orders --> cleaned data 
-- raw_orders --> before_cleaned
-- Q1. Delivered orders after cleaning (all 16 weeks)
SELECT COUNT(*) AS delivered_orders FROM fact_orders;

-- Q2. Net GMV (GMV minus refunds) by city since launch, ranked
SELECT city, ROUND(SUM(gmv - refund), 2) AS net_gmv
FROM fact_orders WHERE post = 1
GROUP BY city ORDER BY net_gmv DESC;

-- Q3. Share of orders since launch that are night orders (%)
SELECT ROUND(100.0 * SUM(CASE WHEN lower(part) = 'night' THEN 1 ELSE 0 END) / COUNT(*), 2) AS night_share_pct
FROM fact_orders WHERE post = 1;

-- Q4. Average order value (GMV) of night and day orders since launch
SELECT part, ROUND(AVG(gmv), 2) AS aov
FROM fact_orders WHERE post = 1 GROUP BY part;

-- Q5. On-time % for night and day orders since launch
SELECT part, ROUND(100.0 * AVG(on_time), 2) AS on_time_pct
FROM fact_orders WHERE post = 1 GROUP BY part;

-- Q6. Contribution margin per order, night and day, since launch
-- (net revenue after discounts - rider - packaging - night store cost; store_cost already shares Rs 2,300 per store-night)
SELECT part, ROUND(AVG(net_revenue - rider_cost - packaging_cost - store_cost), 2) AS margin_per_order
FROM fact_orders WHERE post = 1 GROUP BY part;

-- Q7. City with the most negative margin per night order
SELECT city, ROUND(AVG(net_revenue - rider_cost - packaging_cost - store_cost), 2) AS margin_per_night_order
FROM fact_orders WHERE post = 1 AND part = 'night'
GROUP BY city ORDER BY margin_per_night_order ASC LIMIT 1;

-- Q8. Night repeat rate: % of night customers with 2 or more night orders since launch
SELECT ROUND(100.0 * SUM(CASE WHEN n >= 2 THEN 1 ELSE 0 END) / COUNT(*), 2) AS night_repeat_rate_pct
FROM (SELECT customer_id, COUNT(*) AS n FROM fact_orders
      WHERE post = 1 AND part = 'night' GROUP BY customer_id) AS t;

-- Q9. Refund rate (refunded GMV as % of GMV), night and day, since launch
SELECT part, ROUND(100.0 * SUM(refund) / SUM(gmv), 3) AS refund_rate_pct
FROM fact_orders WHERE post = 1 GROUP BY part;

-- Q10. Duplicate order rows removed (raw rows minus distinct order_id)
SELECT COUNT(*) - COUNT(DISTINCT order_id) AS duplicate_rows_removed FROM raw.orders;

-- Q11. Raw rows with timestamps in UTC (legacy_pos source)
SELECT COUNT(*) AS utc_rows FROM raw.orders WHERE source_system = 'legacy_pos';

-- Q12. Night orders per assigned user since launch, by group, and the % lift
WITH g AS (
  SELECT d.experiment_group,
         COUNT(o.order_id) * 1.0 / COUNT(DISTINCT d.customer_id) AS night_orders_per_user
  FROM dim_customer d
  LEFT JOIN fact_orders o ON o.customer_id = d.customer_id AND o.post = 1 AND o.part = 'night'
  GROUP BY d.experiment_group)
SELECT f.night_orders_per_user AS free_delivery, c.night_orders_per_user AS control,
       ROUND(100.0 * (f.night_orders_per_user / c.night_orders_per_user - 1), 2) AS lift_pct
FROM g f JOIN g c ON f.experiment_group = 'free_delivery' AND c.experiment_group = 'control';

-- DIALECT NOTES
-- MySQL / PostgreSQL / SQLite: LIMIT 1 as written.   SQL Server: write SELECT TOP 1 ... (no LIMIT).
-- PostgreSQL: the subquery alias "AS t" is required (it is included).  MySQL 8+ and PostgreSQL support the WITH clause in Q12.
-- If your tool imports booleans or dates as text, nothing above needs date functions, so it still works.
