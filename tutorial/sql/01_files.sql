-- No database tables required. Run from the repository root.
SELECT version(), current_database(), current_schema();
DESCRIBE SELECT * FROM read_csv('tutorial/data/orders.csv');
SELECT count(*) AS orders, min(order_date) AS first_date, max(order_date) AS last_date
FROM read_csv('tutorial/data/orders.csv');
SELECT filename, count(*) AS rows
FROM read_csv('tutorial/data/*.csv', union_by_name = true, all_varchar = true)
GROUP BY filename ORDER BY filename;
-- The glob above is for inventory only: the files have different business grains!
DESCRIBE SELECT * FROM read_parquet('tutorial/data/order_items.parquet');
SELECT product_id, sum(quantity * unit_price) AS before_discount
FROM read_parquet('tutorial/data/order_items.parquet')
GROUP BY product_id ORDER BY product_id;
SELECT 5 / 2 AS fractional_division, 5 // 2 AS integer_division,
       try_cast('bad-date' AS DATE) AS rejected_date;
