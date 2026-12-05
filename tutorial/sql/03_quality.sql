-- Preserve raw values; distinguish absent data from failed conversions.
CREATE OR REPLACE TEMP TABLE raw_orders AS
SELECT * FROM read_csv('tutorial/data/dirty_orders.csv', all_varchar = true);
CREATE OR REPLACE TEMP VIEW typed_orders AS
SELECT *, try_cast(order_id AS INTEGER) AS typed_order_id,
          try_cast(customer_id AS INTEGER) AS typed_customer_id,
          try_cast(order_date AS DATE) AS typed_order_date
FROM raw_orders;
-- Flags are independent: one row could violate several rules.
SELECT source_row, order_id,
       typed_order_id IS NULL AS invalid_key,
       typed_order_date IS NULL AS invalid_date,
       typed_customer_id IS NULL AS missing_or_invalid_customer,
       typed_customer_id IS NOT NULL AND c.customer_id IS NULL AS orphan_customer,
       status NOT IN ('Completed', 'Cancelled') AS invalid_status
FROM typed_orders t LEFT JOIN lab.customers c ON t.typed_customer_id = c.customer_id
ORDER BY cast(source_row AS INTEGER);
SELECT typed_order_id, count(*) AS occurrences
FROM typed_orders WHERE typed_order_id IS NOT NULL
GROUP BY typed_order_id HAVING count(*) > 1;
-- Anti join: dimension members with no orders, including cancelled orders.
SELECT c.customer_id FROM lab.customers c
ANTI JOIN lab.orders o USING (customer_id)
ORDER BY c.customer_id;
