"""Rebuild fictional SQL tutorial fixtures. Python stdlib + installed DuckDB CLI only."""
import csv
from datetime import date, timedelta
from decimal import Decimal
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / 'tutorial/data'


def write(name, header, rows):
    with (DATA / name).open('w', newline='') as f:
        writer = csv.writer(f)
        writer.writerow(header)
        writer.writerows(rows)


def main():
    DATA.mkdir(parents=True, exist_ok=True)
    write('customers.csv', ['customer_id', 'customer_name', 'region', 'segment'], [
        (i, f'Customer {i:03}', ['North', 'South', 'East', 'West'][(i-1) % 4],
         'Business' if i % 3 == 0 else 'Consumer') for i in range(1, 41)])
    products = [
        (1, 'Notebook', 'Office', '5.00', '2.00'),
        (2, 'Pencil pack', 'Office', '3.00', '1.00'),
        (3, 'Monitor', 'Technology', '240.00', '150.00'),
        (4, 'Keyboard', 'Technology', '60.00', '25.00'),
        (5, 'Desk', 'Furniture', '350.00', '200.00'),
        (6, 'Chair', 'Furniture', '180.00', '90.00')]
    write('products.csv', ['product_id', 'product_name', 'category', 'list_price', 'unit_cost'], products)
    orders, lines, payments = [], [], []
    for i in range(1, 241):
        day = date(2025, 1, 1) + timedelta(days=(i-1) % 180)
        status = 'Cancelled' if i % 12 == 0 else 'Completed'
        orders.append((i, (i-1) % 36 + 1, day.isoformat(), status,
                       'Web' if i % 3 else 'Store'))
        total = Decimal('0')
        for j in range(1, 1 + (i % 3 + 1)):
            product = products[(i+j-2) % 6]
            qty = (i+j) % 4 + 1
            discount = Decimal('0.10') if i % 5 == 0 else Decimal('0')
            lines.append((i, j, product[0], qty, product[3], f'{discount:.2f}'))
            total += (qty * Decimal(product[3]) * (1-discount)).quantize(Decimal('.01'))
        if status == 'Completed':
            # Some orders have split tenders: deliberately different table grains.
            amounts = [total / 2, total / 2] if i % 7 == 0 else [total]
            for amount in amounts:
                payments.append((len(payments)+1, i, f'{amount:.2f}', day.isoformat()))
    write('orders.csv', ['order_id', 'customer_id', 'order_date', 'status', 'channel'], orders)
    write('order_items.csv', ['order_id', 'line_no', 'product_id', 'quantity', 'unit_price', 'discount_rate'], lines)
    write('payments.csv', ['payment_id', 'order_id', 'amount', 'payment_date'], payments)
    write('order_updates.csv', ['order_id', 'status', 'updated_at', 'batch_sequence'], [
        (1, 'Cancelled', '2025-07-01 09:00:00', 1),
        (1, 'Completed', '2025-07-01 10:00:00', 2),
        (2, 'Cancelled', '2025-07-01 11:00:00', 3)])
    write('dirty_orders.csv', ['source_row', 'order_id', 'customer_id', 'order_date', 'status'], [
        (1, '9001', '1', '2025-07-01', 'Completed'),
        (2, '9001', '1', '2025-07-01', 'Completed'),
        (3, '9002', '999', '2025-07-02', 'Completed'),
        (4, '9003', '2', 'not-a-date', 'Completed'),
        (5, '9004', '', '2025-07-03', 'Completed'),
        (6, 'bad-id', '3', '2025-07-04', 'Completed'),
        (7, '9005', '4', '2025-07-05', 'Shipped')])
    # Independent Decimal calculations provide a readable result oracle for SQL.
    months = {}
    order_lookup = {row[0]: row for row in orders}
    for order_id, _, product_id, qty, price, discount in lines:
        order = order_lookup[order_id]
        if order[3] != 'Completed':
            continue
        month = order[2][:7] + '-01'
        bucket = months.setdefault(month, {'orders': set(), 'revenue': Decimal(0), 'cost': Decimal(0)})
        bucket['orders'].add(order_id)
        bucket['revenue'] += (qty * Decimal(price) * (1-Decimal(discount))).quantize(Decimal('.01'))
        bucket['cost'] += qty * Decimal(products[product_id-1][4])
    expected = ROOT / 'tutorial/expected'
    expected.mkdir(exist_ok=True)
    with (expected / 'monthly_revenue.csv').open('w', newline='') as f:
        writer = csv.writer(f)
        writer.writerow(['month', 'completed_orders', 'revenue', 'gross_profit'])
        for month, values in sorted(months.items()):
            writer.writerow([month, len(values['orders']), f"{values['revenue']:.2f}",
                             f"{values['revenue']-values['cost']:.2f}"])
    subprocess.run(['duckdb', '-no-agent', '-bail', ':memory:', '-c',
        "COPY (SELECT * FROM read_csv('tutorial/data/order_items.csv', "
        "types = {'unit_price':'DECIMAL(12,2)', 'discount_rate':'DECIMAL(5,2)'})) "
        "TO 'tutorial/data/order_items.parquet' (FORMAT PARQUET, COMPRESSION ZSTD);"],
        cwd=ROOT, check=True)
    print(f'Wrote fixtures to {DATA}')


if __name__ == '__main__':
    main()
