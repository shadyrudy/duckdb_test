SELECT name, value, description FROM duckdb_settings()
WHERE name IN ('threads','memory_limit','temp_directory','max_temp_directory_size')
ORDER BY name;
SELECT table_schema, table_name, table_type FROM information_schema.tables
WHERE table_schema = 'lab' ORDER BY table_name;
SELECT table_name, constraint_type, constraint_text
FROM duckdb_constraints() WHERE schema_name = 'lab'
ORDER BY table_name, constraint_type;
PRAGMA database_size;
PRAGMA storage_info('lab.order_items');
SELECT * FROM duckdb_memory();
-- Exports overwrite these two lab result files on repeated runs.
COPY (SELECT * FROM lab.line_sales ORDER BY order_id, line_no)
TO 'tutorial/output/completed_sales.parquet' (FORMAT PARQUET, COMPRESSION ZSTD);
COPY (
    SELECT date_trunc('month', order_date)::DATE AS month, sum(revenue) AS revenue
    FROM lab.line_sales GROUP BY month ORDER BY month
) TO 'tutorial/output/monthly_revenue.csv' (HEADER, DELIMITER ',');
SELECT count(*) AS exported_lines, sum(revenue) AS exported_revenue
FROM read_parquet('tutorial/output/completed_sales.parquet');
CHECKPOINT;
