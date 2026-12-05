"""Run the lab in isolation and reconcile it to independently read CSV fixtures."""
import csv
from decimal import Decimal
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def csv_rows(name):
    with (ROOT / 'tutorial/data' / name).open(newline='') as f:
        return list(csv.DictReader(f))


def main():
    orders = {r['order_id']: r for r in csv_rows('orders.csv')}
    products = {r['product_id']: r for r in csv_rows('products.csv')}
    monthly = {}
    line_count = 0
    for line in csv_rows('order_items.csv'):
        order = orders[line['order_id']]
        if order['status'] != 'Completed':
            continue
        line_count += 1
        month = order['order_date'][:7] + '-01'
        item = monthly.setdefault(month, {'orders': set(), 'revenue': Decimal(0), 'cost': Decimal(0)})
        item['orders'].add(line['order_id'])
        quantity = int(line['quantity'])
        item['revenue'] += (quantity * Decimal(line['unit_price']) *
                            (1-Decimal(line['discount_rate']))).quantize(Decimal('.01'))
        item['cost'] += quantity * Decimal(products[line['product_id']]['unit_cost'])
    expected = [dict(month=m, completed_orders=len(v['orders']), revenue=v['revenue'],
                     gross_profit=v['revenue']-v['cost']) for m,v in sorted(monthly.items())]
    total = sum(v['revenue'] for v in monthly.values())
    assert (len(orders), line_count, total) == (240, 460, Decimal('143393.60'))
    assert sum(Decimal(r['amount']) for r in csv_rows('payments.csv')) == total
    with (ROOT / 'tutorial/expected/monthly_revenue.csv').open(newline='') as f:
        golden = [dict(month=r['month'], completed_orders=int(r['completed_orders']),
                       revenue=Decimal(r['revenue']), gross_profit=Decimal(r['gross_profit']))
                  for r in csv.DictReader(f)]
    assert golden == expected, 'Expected CSV differs from source calculations'

    with tempfile.TemporaryDirectory(prefix='duckdb-dba-tutorial-') as tmp:
        work = Path(tmp)
        shutil.copytree(ROOT / 'tutorial/data', work / 'tutorial/data')
        (work / 'tutorial/output').mkdir()
        database = 'tutorial/output/check.duckdb'
        restored = 'tutorial/output/restored.duckdb'

        def execute(sql, db=database, as_json=False):
            args = ['duckdb', '-no-agent', '-bail']
            if as_json:
                args.append('-json')
            result = subprocess.run(args + [db], input=sql, text=True, capture_output=True, cwd=work)
            if result.returncode:
                raise RuntimeError(f'DuckDB failed:\n{result.stderr}\n{result.stdout[-2000:]}')
            if as_json:
                # The CLI serializes DECIMAL as JSON strings to preserve precision.
                return json.loads(result.stdout, parse_float=Decimal, object_hook=lambda row: {
                    key: Decimal(value) if key in {'revenue', 'gross_profit'} and value is not None else value
                    for key, value in row.items()
                })
            return result.stdout

        def query(sql, db=database):
            return execute(sql, db, as_json=True)

        for script in sorted((ROOT / 'tutorial/sql').glob('*.sql')):
            sql = script.read_text()
            # Assertions run in the same connection as the lesson's TEMP objects.
            if script.name.startswith('03_'):
                sql += """
                SELECT CASE WHEN
                    (SELECT count(*) FROM typed_orders) = 7 AND
                    (SELECT count(*) FROM typed_orders WHERE typed_order_id IS NULL) = 1 AND
                    (SELECT count(*) FROM typed_orders WHERE typed_order_date IS NULL) = 1 AND
                    (SELECT count(*) FROM typed_orders WHERE typed_customer_id IS NULL) = 1 AND
                    (SELECT count(*) FROM typed_orders t ANTI JOIN lab.customers c
                     ON t.typed_customer_id = c.customer_id WHERE t.typed_customer_id IS NOT NULL) = 1 AND
                    (SELECT count(*) FROM typed_orders WHERE typed_order_id = 9001) = 2 AND
                    (SELECT count(*) FROM typed_orders WHERE status NOT IN ('Completed','Cancelled')) = 1
                    THEN 'quality checks passed' ELSE error('Quality checks failed') END;
                """
            if script.name.startswith('06_'):
                sql += """
                SELECT CASE WHEN
                    (SELECT status FROM order_work WHERE order_id=1) = 'Completed' AND
                    (SELECT status FROM order_work WHERE order_id=2) = 'Cancelled' AND
                    (SELECT status FROM lab.orders WHERE order_id=2) = 'Completed' AND
                    (SELECT count(*) FROM sales_snapshot) = 460
                    THEN 'transaction checks passed' ELSE error('Transaction checks failed') END;
                """
            db = restored if script.name.startswith('10_') else database
            output = execute(sql, db)
            if script.name.startswith('06_'):
                assert 'Cancelled' in output and 'Completed' in output
            print(f'PASS {script.name}')

        monthly_sql = """
            SELECT date_trunc('month',order_date)::DATE AS month,
                   count(DISTINCT order_id) AS completed_orders,
                   sum(revenue) AS revenue, sum(revenue-cost) AS gross_profit
            FROM lab.line_sales GROUP BY month ORDER BY month;
        """
        assert query(monthly_sql) == expected
        assert query(monthly_sql, restored) == expected
        for name in ['customers', 'products', 'orders', 'order_items', 'payments', 'line_sales']:
            # Compare complete restored relations in both directions, including duplicates.
            execute(f"""
                ATTACH '{restored}' AS recovery (READ_ONLY);
                SELECT CASE WHEN NOT EXISTS (
                    (SELECT * FROM lab.{name} EXCEPT ALL SELECT * FROM recovery.lab.{name})
                    UNION ALL
                    (SELECT * FROM recovery.lab.{name} EXCEPT ALL SELECT * FROM lab.{name})
                ) THEN 'matched' ELSE error('Restore mismatch: {name}') END;
            """)
        constraints = """
            SELECT table_name, constraint_type, constraint_text
            FROM duckdb_constraints() WHERE schema_name='lab'
            ORDER BY table_name,constraint_type,constraint_text;
        """
        assert query(constraints) == query(constraints, restored)
        assert query("SELECT count(*) AS n, sum(revenue) AS revenue FROM read_parquet('tutorial/output/completed_sales.parquet')") == [dict(n=line_count, revenue=total)]
        parquet_match = query("""
            SELECT count(*) AS differences FROM (
                (SELECT * FROM lab.order_items EXCEPT ALL SELECT * FROM read_parquet('tutorial/data/order_items.parquet'))
                UNION ALL
                (SELECT * FROM read_parquet('tutorial/data/order_items.parquet') EXCEPT ALL SELECT * FROM lab.order_items)
            );
        """)
        assert parquet_match == [dict(differences=0)]
        print('PASS independent Decimal totals, monthly expectations, CSV/Parquet parity, exports, restored rows/views/constraints')
    print('All checks passed; temporary verification databases removed.')


if __name__ == '__main__':
    main()
