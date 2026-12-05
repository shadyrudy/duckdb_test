-- Run ONLY in a new, empty database (see README).
IMPORT DATABASE 'tutorial/output/backup';
SELECT count(*) AS restored_orders FROM lab.orders;
SELECT count(*) AS restored_lines, sum(revenue) AS restored_revenue FROM lab.line_sales;
