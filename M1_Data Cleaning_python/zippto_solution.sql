CREATE TABLE raw AS SELECT * FROM read_csv('orders.csv', header=true, types={'created_at':'VARCHAR'});
CREATE TABLE cust AS SELECT * FROM 'customers.csv'; CREATE TABLE stores AS SELECT * FROM 'stores.csv';
CREATE TABLE expt AS SELECT * FROM 'experiment_assignment.csv'; CREATE TABLE rider_cost AS SELECT * FROM 'cost_rider_by_hour.csv';
-- 1 timestamps to IST, 2 city spellings, 3 refund key
CREATE TABLE std AS SELECT * EXCLUDE(city, created_at),
 CASE lower(trim(city)) WHEN 'bengaluru' THEN 'Bengaluru' WHEN 'bangalore' THEN 'Bengaluru' WHEN 'blr' THEN 'Bengaluru'
  WHEN 'mumbai' THEN 'Mumbai' WHEN 'bombay' THEN 'Mumbai' WHEN 'gurugram' THEN 'Gurugram' WHEN 'gurgaon' THEN 'Gurugram'
  WHEN 'hyderabad' THEN 'Hyderabad' WHEN 'hyd' THEN 'Hyderabad' END AS city,
 CASE WHEN source_system='legacy_pos' THEN replace(replace(created_at,'T',' '),'Z','')::TIMESTAMP + INTERVAL '330 minutes'
      ELSE created_at::TIMESTAMP END AS ts,
 regexp_replace(order_id,'-R$','') AS base_id
FROM raw;
-- 4 drop test orders, 5 dedupe (one row per order_id)
CREATE TABLE uniq AS SELECT * FROM std QUALIFY row_number() OVER (PARTITION BY order_id ORDER BY source_system, ts)=1;
CREATE TABLE dedup AS SELECT * FROM uniq WHERE NOT is_test;
CREATE TABLE orders AS SELECT d.*, hour(d.ts) AS hr, CASE WHEN hour(d.ts)<4 THEN 'night' ELSE 'day' END AS part,
  d.ts>=TIMESTAMP '2026-09-28' AS post, coalesce(r.refund,0) AS refund
FROM dedup d LEFT JOIN (SELECT base_id, sum(-gmv) refund FROM dedup WHERE status='REFUNDED' GROUP BY 1) r USING(base_id)
WHERE d.status='DELIVERED';
CREATE TABLE store_night AS SELECT store_id, city, count(*) n FROM orders WHERE post AND part='night' GROUP BY 1,2;
CREATE TABLE cm AS SELECT o.*, 0.22*(gmv-discount)+o.delivery_fee AS net_rev, rc.rider_cost_per_order AS rider, 7.0 AS pack,
 CASE WHEN part='night' AND post THEN 2300.0/count(*) OVER (PARTITION BY store_id, ts::date, part) ELSE 0 END AS store_cost
 FROM orders o JOIN rider_cost rc ON rc.hour=o.hr;

-- 12 business questions (DuckDB)

-- Q1
SELECT count(*) AS delivered_orders FROM orders;

-- Q2
SELECT city, round(sum(gmv),2) gmv, round(sum(refund),2) refunds, round(sum(gmv-refund),2) net_gmv FROM orders WHERE post GROUP BY city ORDER BY net_gmv DESC;

-- Q3
SELECT count(*) FILTER (WHERE part='night') night, count(*) total, round(100.0*count(*) FILTER (WHERE part='night')/count(*),2) pct FROM orders WHERE post;

-- Q4
SELECT part, round(avg(gmv),2) aov, count(*) n FROM orders WHERE post GROUP BY part ORDER BY part;

-- Q5
SELECT part, round(100*avg((delivered_minutes<=promised_minutes)::INT),2) on_time_pct FROM orders WHERE post GROUP BY part ORDER BY part;

-- Q6
WITH a AS (SELECT part, count(*) n, sum(0.22*(gmv-discount)+delivery_fee-rider_cost_per_order-7) contrib FROM orders JOIN rider_cost ON hour=hr WHERE post GROUP BY part),
s AS (SELECT 2300.0*(SELECT count(*) FROM stores WHERE night_enabled)*(SELECT count(DISTINCT ts::DATE) FROM orders WHERE post AND part='night') AS cost)
SELECT part, n, round((contrib - CASE WHEN part='night' THEN cost ELSE 0 END)/n,2) cm_per_order FROM a, s ORDER BY part;

-- Q7
SELECT city, count(*) n, round(avg(net_rev-rider-pack),2) before_store, round(avg(store_cost),2) store, round(avg(net_rev-rider-pack-store_cost),2) cm_per_order FROM cm WHERE post AND part='night' GROUP BY city ORDER BY cm_per_order;

-- Q8
WITH c AS (SELECT customer_id, count(*) n FROM orders WHERE post AND part='night' GROUP BY 1) SELECT count(*) night_customers, count(*) FILTER (WHERE n>=2) repeaters, round(100.0*count(*) FILTER (WHERE n>=2)/count(*),2) pct FROM c;

-- Q9
SELECT part, round(sum(refund),2) refunded, round(sum(gmv),2) gmv, round(100*sum(refund)/sum(gmv),3) refund_pct FROM orders WHERE post GROUP BY part ORDER BY part;

-- Q10
SELECT (SELECT count(*) FROM std)-(SELECT count(*) FROM uniq) AS duplicate_rows;

-- Q11
SELECT count(*) AS utc_rows FROM raw WHERE source_system='legacy_pos';

-- Q12
WITH u AS (SELECT e.customer_id, e.experiment_group g, count(o.order_id) n FROM expt e LEFT JOIN orders o ON o.customer_id=e.customer_id AND o.post AND o.part='night' GROUP BY 1,2),
a AS (SELECT g, count(*) users, sum(n) orders, avg(n) per_user FROM u GROUP BY g)
SELECT g, users, orders, round(per_user,4) per_user, round(100*(per_user/(SELECT per_user FROM a WHERE g='control')-1),2) lift_pct FROM a ORDER BY g;
