-- Repeatable reset of ONLY the lab schema in the connected database.
-- Always connect to tutorial/output/dba_lab.duckdb for this tutorial.
BEGIN TRANSACTION;
DROP SCHEMA IF EXISTS lab CASCADE;
CREATE SCHEMA lab;
CREATE TABLE lab.customers (
    customer_id INTEGER PRIMARY KEY,
    customer_name VARCHAR NOT NULL,
    region VARCHAR NOT NULL,
    segment VARCHAR NOT NULL
);
CREATE TABLE lab.products (
    product_id INTEGER PRIMARY KEY,
    product_name VARCHAR NOT NULL,
    category VARCHAR NOT NULL,
    list_price DECIMAL(12,2) NOT NULL CHECK (list_price >= 0),
    unit_cost DECIMAL(12,2) NOT NULL CHECK (unit_cost >= 0)
);
CREATE TABLE lab.orders (
    order_id INTEGER PRIMARY KEY,
    customer_id INTEGER NOT NULL REFERENCES lab.customers(customer_id),
    order_date DATE NOT NULL,
    status VARCHAR NOT NULL CHECK (status IN ('Completed', 'Cancelled')),
    channel VARCHAR NOT NULL
);
CREATE TABLE lab.order_items (
    order_id INTEGER REFERENCES lab.orders(order_id),
    line_no INTEGER,
    product_id INTEGER NOT NULL REFERENCES lab.products(product_id),
    quantity INTEGER NOT NULL CHECK (quantity > 0),
    unit_price DECIMAL(12,2) NOT NULL CHECK (unit_price >= 0),
    discount_rate DECIMAL(5,2) NOT NULL CHECK (discount_rate BETWEEN 0 AND 1),
    PRIMARY KEY (order_id, line_no)
);
CREATE TABLE lab.payments (
    payment_id INTEGER PRIMARY KEY,
    order_id INTEGER NOT NULL REFERENCES lab.orders(order_id),
    amount DECIMAL(12,2) NOT NULL CHECK (amount > 0),
    payment_date DATE NOT NULL
);
COPY lab.customers FROM 'tutorial/data/customers.csv' (HEADER, DELIMITER ',');
COPY lab.products FROM 'tutorial/data/products.csv' (HEADER, DELIMITER ',');
COPY lab.orders FROM 'tutorial/data/orders.csv' (HEADER, DELIMITER ',');
COPY lab.order_items FROM 'tutorial/data/order_items.csv' (HEADER, DELIMITER ',');
COPY lab.payments FROM 'tutorial/data/payments.csv' (HEADER, DELIMITER ',');
CREATE VIEW lab.line_sales AS
SELECT o.order_id, i.line_no, o.customer_id, o.order_date, o.channel,
       i.product_id, i.quantity,
       CAST(round(i.quantity * i.unit_price * (1 - i.discount_rate), 2) AS DECIMAL(14,2)) AS revenue,
       CAST(i.quantity * p.unit_cost AS DECIMAL(14,2)) AS cost
FROM lab.orders o
JOIN lab.order_items i USING (order_id)
JOIN lab.products p USING (product_id)
WHERE o.status = 'Completed';
COMMIT;
SELECT 'customers' AS object_name, count(*) AS rows FROM lab.customers
UNION ALL SELECT 'products', count(*) FROM lab.products
UNION ALL SELECT 'orders', count(*) FROM lab.orders
UNION ALL SELECT 'order_items', count(*) FROM lab.order_items
UNION ALL SELECT 'payments', count(*) FROM lab.payments
ORDER BY object_name;
