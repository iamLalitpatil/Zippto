"""Ask the data (free version): no API key, no internet.
Turns plain-English questions into SQL with keyword rules, runs them on the exported CSVs, and shows the SQL.
Usage in a notebook:  ask("margin per order by city at night")      In a terminal:  python ask_the_data_free.py"""
import re, os, duckdb, pandas as pd
pd.set_option('display.width',200); pd.set_option('display.float_format','{:,.2f}'.format)
con = duckdb.connect()
con.execute("CREATE VIEW f AS SELECT f.*, d.city, d.experiment_group AS grp FROM 'fact_orders.csv' f JOIN 'dim_customer.csv' d USING(customer_id)")
CITIES = ['Bengaluru','Mumbai','Gurugram','Hyderabad']
BAND = "CASE WHEN hr<4 THEN '1: 00-04 night' WHEN hr<12 THEN '2: 04-12' WHEN hr<17 THEN '3: 12-17' WHEN hr<22 THEN '4: 17-22' ELSE '5: 22-24' END"
METRICS = [  # (keywords, label, SQL expression)
 (['share of orders','night share','percent of orders','% of orders'], 'night share of orders (%)', "100.0*avg((part='night')::INT)"),
 (['repeat'], 'repeat rate (%)', None),
 (['total margin','total contribution','total profit'], 'total margin (Rs)', "sum(cm)"),
 (['margin per order','contribution margin per','margin/order','profit per order','margin'], 'margin per order (Rs)', "sum(cm)/count(*)"),
 (['aov','average order value','basket'], 'AOV (Rs)', "avg(gmv)"),
 (['on-time','on time','ontime'], 'on-time (%)', "100.0*avg(on_time)"),
 (['refund'], 'refund rate (% of GMV)', "100.0*sum(refund)/sum(gmv)"),
 (['gmv','sales','revenue'], 'GMV (Rs)', "sum(gmv)"),
 (['how many','number of orders','orders','count'], 'orders', "count(*)")]
DIMS = [(['by city','per city','each city','which city','every city','city wise','city-wise'], 'city', 'city'),
        (['by store','per store','each store','which store','store wise','store-wise'], 'store', 'store_id'),
        (['by hour band','per hour band','by band','hour band'], 'hour_band', BAND),
        (['by week','per week','weekly','each week'], 'week', "date_trunc('week', order_date)::DATE"),
        (['by group','per group','free delivery vs','vs control','versus control','experiment','by experiment'], 'experiment_group', 'grp'),
        (['night vs day','day vs night','night and day','by part','night versus day','by time of day'], 'part', 'part')]
EXAMPLES = ["what share of orders since launch are at night",
 "margin per order by part", "margin per order by city at night", "which city has the lowest margin at night",
 "aov night vs day", "on-time percentage night vs day", "refund rate night vs day",
 "repeat rate at night", "how many orders by city", "gmv by city", "margin per order by hour band",
 "night orders per customer free delivery vs control", "orders by store at night", "margin per order by week at night"]
def ask(question, show_sql=True):
    t = question.lower().strip()
    if t in ('help','examples','?'): print("Try:\n - " + "\n - ".join(EXAMPLES)); return
    # filters
    where, notes = [], []
    if re.search(r'all weeks|overall|whole period|all time|16 weeks', t): notes.append('all 16 weeks')
    elif re.search(r'before launch|pre.?launch|prior to launch', t): where.append("NOT post"); notes.append('before launch')
    else: where.append("post"); notes.append('since launch (28 Sep 2026)')
    only_night = re.search(r'\bnight|midnight|00:00', t) and not re.search(r'night (vs|and|versus) day|day (vs|and) night|by part', t)
    only_day = re.search(r'\bday (orders|only)|daytime|during the day', t)
    if only_night and not re.search(r'night share|share of orders', t): where.append("part='night'"); notes.append('night orders only')
    elif only_day: where.append("part='day'"); notes.append('day orders only')
    for c in CITIES:
        if c.lower() in t or (c=='Bengaluru' and 'bangalore' in t): where.append(f"city='{c}'"); notes.append(c)
    if re.search(r'control', t) and not re.search(r'vs control|versus control', t): where.append("grp='control'"); notes.append('control group')
    if re.search(r'only free|free delivery group', t): where.append("grp='free_delivery'"); notes.append('free-delivery group')
    dim = next(((lab, expr) for kw, lab, expr in DIMS if any(k in t for k in kw)), None)
    # special: orders per customer (experiment)
    if re.search(r'per (customer|user)', t):
        wh = [w for w in where if not w.startswith(('part','NOT post','post'))]
        post_part = "AND f.post " + ("AND f.part='night'" if only_night else "AND f.part='day'" if only_day else "")
        sql = f"""SELECT d.experiment_group AS grp, count(DISTINCT d.customer_id) AS customers, count(f.order_id) AS orders,
 count(f.order_id)::DOUBLE/count(DISTINCT d.customer_id) AS orders_per_customer
FROM 'dim_customer.csv' d LEFT JOIN 'fact_orders.csv' f ON f.customer_id=d.customer_id {post_part}
{'WHERE ' + ' AND '.join(w.replace('grp','d.experiment_group').replace('city','d.city') for w in wh) if wh else ''} GROUP BY 1 ORDER BY 1"""
        return _run(sql, 'orders per customer', notes, show_sql)
    metric = next(((lab, expr) for kw, lab, expr in METRICS if any(k in t for k in kw)), None)
    if metric is None:
        print("Sorry, I didn't understand. Type help to see example questions."); return
    lab, expr = metric
    wh = ' AND '.join(where) if where else 'TRUE'
    if expr is None:   # repeat rate
        g = f"{dim[1]}, " if dim else ''
        sql = f"""SELECT {g.rstrip(', ') + ' AS ' + dim[0] + ',' if dim else ''} 100.0*avg((n>=2)::INT) AS repeat_rate_pct, count(*) AS customers
FROM (SELECT {dim[1] + ' AS ' + dim[0] + ',' if dim else ''} customer_id, count(*) n FROM f WHERE {wh} GROUP BY {'1,2' if dim else '1'})
{'GROUP BY 1 ORDER BY 1' if dim else ''}"""
    else:
        sql = f"SELECT {dim[1] + ' AS ' + dim[0] + ', ' if dim else ''}{expr} AS value, count(*) AS orders FROM f WHERE {wh} {'GROUP BY 1 ORDER BY ' + ('1' if dim[0] in ('week','hour_band','part','experiment_group') else '2' if False else '2') if dim else ''}"
        if dim and re.search(r'lowest|worst|most negative|least|highest|best|most|top', t):
            asc = 'ASC' if re.search(r'lowest|worst|most negative|least', t) else 'DESC'
            sql = sql.rsplit('ORDER BY',1)[0] + f"ORDER BY 2 {asc} LIMIT 1"
        elif dim and dim[0] in ('city','store'): sql = sql.rsplit('ORDER BY',1)[0] + "ORDER BY 2 DESC"
    return _run(sql, lab, notes, show_sql)
def _run(sql, label, notes, show_sql):
    df = con.execute(sql).df()
    print(f"\n{label} | " + ', '.join(notes)); print(df.to_string(index=False))
    if show_sql: print("\nSQL used:\n" + sql.strip())
    return df
if __name__ == '__main__':
    print("Ask the data. Type 'help' for examples, 'quit' to stop.")
    while True:
        q = input("\n> ")
        if q.strip().lower() == 'quit': break
        ask(q)
