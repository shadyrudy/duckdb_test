-- DML exercises use disposable TEMP tables; the lab facts remain stable.
CREATE OR REPLACE TEMP TABLE order_work AS SELECT * FROM lab.orders;
BEGIN TRANSACTION;
UPDATE order_work SET status = 'Cancelled' WHERE order_id = 1;
SELECT order_id, status FROM order_work WHERE order_id = 1;
ROLLBACK;
SELECT order_id, status FROM order_work WHERE order_id = 1;
-- Latest record wins is an explicit business rule; sequence breaks timestamp ties.
CREATE OR REPLACE TEMP TABLE latest_updates AS
SELECT * FROM read_csv('tutorial/data/order_updates.csv')
QUALIFY row_number() OVER (
    PARTITION BY order_id ORDER BY updated_at DESC, batch_sequence DESC) = 1;
BEGIN TRANSACTION;
MERGE INTO order_work AS target
USING latest_updates AS source ON target.order_id = source.order_id
WHEN MATCHED THEN UPDATE SET status = source.status;
COMMIT;
SELECT order_id, status FROM order_work WHERE order_id IN (1,2) ORDER BY order_id;
-- A view is stored SQL; CTAS materializes rows but does not copy PK/FK constraints.
CREATE OR REPLACE TEMP TABLE sales_snapshot AS SELECT * FROM lab.line_sales;
SELECT count(*) AS snapshot_lines FROM sales_snapshot;
