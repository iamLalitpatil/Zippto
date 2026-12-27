Zippto Night Owl: analysis of midnight-to-4 AM delivery

Question: do night orders burn cash (CFO), or build a habit (Growth)?
Answer: night orders lose about Rs 21.52 each (Rs 631,513 over 8 weeks), and free delivery does not pay for itself. Restore the fee, keep nights in Bengaluru and Mumbai on a paid test, close them in Gurugram and Hyderabad.

Links
Report (detailed): https://drive.google.com/drive/u/0/folders/1ve3XtVh2ShwNEoemUtK38DZC800n_n7C
Live dashboard: https://datastudio.google.com/s/nGEx29QvVbQ
Repository layout
Path	What it is
sql/zippto_solution.sql	--> Cleaning (M1) 
_twelve_questions.sql--> 12 questions (M3), DuckDB SQL

notebooks/zippto_cleaning.ipynb	Step-by-step cleaning with the cleaning log (M1)
python/export.py	Builds fact_orders.csv and dim_customer.csv for the dashboard
M4_and_Bonus --> COntains solution for Experiment M4 and Bonus Questions

dashboard/	Dashboard page and link
How to run
Put the dataset CSVs and the scripts in one folder (the raw data is not stored in this repo because of its size).
pip install duckdb pandas scipy matplotlib jupyter
Run zippto_cleaning.ipynb, then python export.py, python m4_experiment.py, python bonus.py.
Key definitions
Night: 00:00-04:00 IST. Since launch: on or after 28 Sep 2026 00:00 IST. Analysis uses cleaned, delivered orders.
Net revenue = 22% x (GMV - discount) + delivery fee. Contribution margin = net revenue - rider cost (by IST hour) - Rs 7 packaging - night store cost (Rs 2,300 per night-enabled store per night, shared over that store-night's orders).
Refunds are shown separately and are not deducted from margin (the cost sheet does not include them). A sensitivity with refunds deducted is in the report.
Cleaning summary

340,249 raw rows -> 3,702 duplicates and 900 test orders removed -> 10,005 refunds attached to their orders -> 8,661 cancellations excluded -> 316,981 delivered orders. 102,224 UTC rows converted to IST; 13 city spellings mapped to 4.
