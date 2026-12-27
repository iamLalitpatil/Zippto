import duckdb
con = duckdb.connect()
con.execute(open('zippto_solution.sql').read())
con.execute("""COPY (SELECT order_id, customer_id, store_id, ts AS order_ts, ts::DATE AS order_date, hr, part, post,
  gmv, discount, delivery_fee, refund, (delivered_minutes<=promised_minutes)::INT AS on_time,
  net_rev, rider, pack, store_cost, net_rev-rider-pack-store_cost AS cm
  FROM cm) TO 'fact_orders.csv' (HEADER)""")
con.execute("""COPY (SELECT c.*, e.experiment_group FROM cust c JOIN expt e USING(customer_id))
  TO 'dim_customer.csv' (HEADER)""")
print(con.sql("SELECT count(*), sum(store_cost), avg(net_rev-rider-pack-store_cost) FILTER (WHERE post AND part='night') FROM cm"))
