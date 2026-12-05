ANALYZE;
EXPLAIN SELECT product_id, sum(revenue) FROM lab.line_sales GROUP BY product_id;
EXPLAIN ANALYZE
SELECT product_id, sum(quantity * unit_price) AS gross
FROM read_parquet('tutorial/data/order_items.parquet')
WHERE product_id = 3 GROUP BY product_id;
-- Larger optional experiment, temporary and bounded: one million rows.
CREATE OR REPLACE TEMP TABLE scan_demo AS
SELECT i AS id, DATE '2025-01-01' + cast(i % 365 AS INTEGER) AS event_date,
       cast(i % 1000 AS INTEGER) AS customer_id, cast(i % 100 AS INTEGER) AS amount
FROM range(1000000) t(i);
EXPLAIN ANALYZE SELECT sum(amount) FROM scan_demo WHERE id = 424242;
CREATE INDEX scan_demo_id ON scan_demo(id);
EXPLAIN ANALYZE SELECT sum(amount) FROM scan_demo WHERE id = 424242;
EXPLAIN ANALYZE SELECT customer_id, sum(amount) FROM scan_demo GROUP BY customer_id;
DROP TABLE scan_demo;
