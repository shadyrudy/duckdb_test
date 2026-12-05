-- Contract: revenue = completed line amount after discount, excluding tax/shipping/refunds.
-- Cost uses this lab's fixed product cost, not a historical cost ledger.
SELECT date_trunc('month', order_date)::DATE AS month,
       count(DISTINCT order_id) AS completed_orders,
       sum(revenue) AS revenue, sum(revenue-cost) AS gross_profit,
       round(100.0 * sum(revenue-cost) / nullif(sum(revenue),0), 2) AS margin_pct,
       round(sum(revenue) / nullif(count(DISTINCT order_id),0), 2) AS average_order_value
FROM lab.line_sales GROUP BY month ORDER BY month;
-- Scaffold a calendar: a missing month must not silently disappear.
WITH months AS (
    SELECT d::DATE AS month
    FROM generate_series(DATE '2025-01-01', DATE '2025-07-01', INTERVAL '1 month') AS t(d)
), sales AS (
    SELECT date_trunc('month', order_date)::DATE AS month, sum(revenue) AS revenue
    FROM lab.line_sales GROUP BY month
), monthly AS (
    SELECT m.month, coalesce(s.revenue,0) AS revenue FROM months m LEFT JOIN sales s USING (month)
), previous AS (
    SELECT *, lag(revenue) OVER (ORDER BY month) AS previous_revenue FROM monthly
)
SELECT month, revenue, previous_revenue,
       round(100.0*(revenue-previous_revenue)/nullif(previous_revenue,0),2) AS mom_pct,
       sum(revenue) OVER (ORDER BY month ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS running_revenue
FROM previous ORDER BY month;
-- Top two products per region. Deterministic tie-breaker with row_number.
WITH product_sales AS (
    SELECT c.region, p.product_id, p.product_name, sum(s.revenue) AS revenue
    FROM lab.line_sales s
    JOIN lab.customers c USING (customer_id)
    JOIN lab.products p USING (product_id)
    GROUP BY c.region, p.product_id, p.product_name
)
SELECT *, row_number() OVER (PARTITION BY region ORDER BY revenue DESC, product_id) AS position
FROM product_sales
QUALIFY position <= 2
ORDER BY region, position;
