-- Deliberately wrong: line rows multiply payment rows within an order.
SELECT sum(s.revenue) AS inflated_revenue, sum(p.amount) AS inflated_payments
FROM lab.line_sales s JOIN lab.payments p USING (order_id);
-- Correct: aggregate each fact to one row per order before joining.
WITH sales AS (
    SELECT order_id, sum(revenue) AS revenue FROM lab.line_sales GROUP BY order_id
), payments AS (
    SELECT order_id, sum(amount) AS paid FROM lab.payments GROUP BY order_id
)
SELECT count(*) AS reconciled_orders, sum(revenue) AS revenue, sum(paid) AS paid,
       sum(revenue - coalesce(paid,0)) AS outstanding
FROM sales LEFT JOIN payments USING (order_id);
-- Exception report: expected zero rows. FULL JOIN also catches payments without sales.
WITH sales AS (
    SELECT order_id, sum(revenue) AS revenue FROM lab.line_sales GROUP BY order_id
), payments AS (
    SELECT order_id, sum(amount) AS paid FROM lab.payments GROUP BY order_id
)
SELECT order_id, revenue, paid FROM sales FULL JOIN payments USING (order_id)
WHERE coalesce(revenue,0) <> coalesce(paid,0);
