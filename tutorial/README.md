# DuckDB fundamentals for a SQL Server DBA

This is a hands-on transition guide for someone who already understands joins,
keys, transactions, execution plans, and database operations. You will build a
small analytical database, query files without loading them, catch incorrect
totals, inspect plans, and perform a restore. Allow about two to three hours,
including the exercises. All examples use fictional data and local files.

**Tested on DuckDB v2.0.1.** SQL files are the runnable lesson source; read each
lesson here, then run its script and experiment with individual statements.
No Python package, server setup, extension download, or cloud account is needed.
Python 3 is only needed to regenerate fixtures or run the optional verifier.

## Start here: terminal versus SQL prompt

Run these commands in your **operating system terminal**, from this workspace:

```sh
cd /Users/shadyrudy/Documents/vscode/duckdb_test
duckdb tutorial/output/dba_lab.duckdb
```

This opens a separate persistent lab database. You can leave your quickstart
database open because it is a different file. Only one CLI should directly open
the lab file for writing at a time.

At the **DuckDB prompt**, run:

```text
.bail on
.timer on
.read tutorial/sql/01_files.sql
.read tutorial/sql/02_load.sql
```

Dot commands belong to the CLI and take no semicolon. SQL statements end in `;`.
Paths resolve from the directory where you launched DuckDB, **not** from the
directory containing the `.sql` script. `.help`, `.tables`, and `.schema` help
you navigate; `.exit` closes the CLI. You can also run a script from the terminal:

```sh
duckdb -bail tutorial/output/dba_lab.duckdb < tutorial/sql/04_analytics.sql
```

Run lessons 01–09 in order in the lab database. Lesson 10 needs a **new empty
database**, as shown in the recovery lesson. Lesson 02 drops and rebuilds the
`lab` schema in whichever database is connected; use the dedicated lab file.
Lessons 03, 06, and 07 use temporary objects that disappear when that CLI closes.
Scripts 01–08 can be repeated after loading; 09 uses a backup destination and 10
imports into an empty database. See lesson 12 before repeating the recovery lab.

## 1. Change the operational model

In this lab DuckDB runs inside the CLI process. Its execution engine is designed
for analytical scans and aggregations and uses column-oriented storage and
vectorized execution. You should recognize familiar relational concepts, but
rethink the service, storage, and maintenance model. The best first use here is
an analytical workbench for extracts and files, alongside your SQL Server work.
[DuckDB overview](https://duckdb.org/docs/2.0/).

| SQL Server habit or concept | DuckDB practice in this lab |
|---|---|
| Connect to a running instance | Start a CLI process and open a database file |
| Database data/log files managed by a service | Persistent `.duckdb` file, with WAL and temporary spill files as needed |
| `tempdb`, `#temp` tables | `CREATE TEMP TABLE`; lifetime is the connection; spill directory is configurable |
| Rowstore and columnstore design decisions | Start with column-oriented scans, projection, filters, and data ordering |
| Nonclustered indexes for many access paths | Consider ART indexes for selective lookups; measure before adding |
| Bulk load before analysis | Query CSV/Parquet directly, or load typed tables when reuse/integrity warrants it |
| SQL Agent jobs | Schedule CLI/app scripts through your OS or orchestrator |
| Logins, users, and database role grants | For local embedded use, control the process and file access through the OS |
| Full/differential/log backup chain | Design file-copy or export/restore procedures around the required recovery point |

For **direct embedded access to one native database file**, one process owns
read/write access. Multiple read-only processes can share it when no process
has it open for writing. Within one process, multiple connections can work
concurrently; conflicting updates use optimistic conflict detection. An app
should retry an aborted transaction as a unit where appropriate. DuckDB 2.0 also
offers the Quack remote protocol for a server arrangement; that is a separate
deployment, outside this local-file lab. Do not interpret the embedded rule as
“DuckDB can never serve multiple clients.”
[Concurrency](https://duckdb.org/docs/2.0/connect/concurrency).

**DBA question:** Who owns the file, when can other processes open it, and how
will jobs avoid competing for write access? Two terminal windows opening the
same file are two processes, unlike two sessions inside one SQL Server service.

## 2. Know the source data and its grain

All source files are already supplied in [data](data/). Blank fields in the dirty
CSV are interpreted as NULL in these examples. Dates use ISO `YYYY-MM-DD`.
Amounts are fictional USD; discount rates are fractions (`0.10` means 10%).

| File | Grain / key | Rows | Purpose |
|---|---|---:|---|
| `customers.csv` | One customer / `customer_id` | 40 | Region and segment; four customers have no orders |
| `products.csv` | One product / `product_id` | 6 | Category, list price, fixed unit cost |
| `orders.csv` | One order / `order_id` | 240 | Jan 1–Jun 29, 2025; 220 completed, 20 cancelled |
| `order_items.csv` | One order line / `(order_id,line_no)` | 480 | Quantity, price, discount |
| `order_items.parquet` | Same 480 lines and values | 480 | Typed columnar version for file queries |
| `payments.csv` | One payment / `payment_id` | 252 | Some completed orders have two payments |
| `dirty_orders.csv` | One received source record / `source_row` | 7 | Duplicate, orphan, missing value, invalid date/key/status |
| `order_updates.csv` | One change event / `batch_sequence` | 3 | Two changes to order 1 and one to order 2 |

The sources are deterministic teaching fixtures, not representative sales
behavior. Orders 1–240 cycle across 180 dates; the first 60 dates get a second
order. Consequently a March revenue drop does not prove a business decline.
July has **no source coverage**. The July zero in a later query illustrates a
calendar join; it is not evidence of zero actual July sales.

**Business definitions used throughout:** completed-order revenue is the sum of
line-level `round(quantity * unit_price * (1-discount_rate), 2)`. Cancelled orders
are excluded. Tax, shipping, refunds, and currency conversion are outside the
model. Gross profit subtracts quantity times the fixed product cost. Average
order value divides revenue by distinct completed orders. No payment timing or
revenue-recognition policy is implied by this toy model.

## 3. Query files first; decide whether to load later

Run [01_files.sql](sql/01_files.sql):

```text
.read tutorial/sql/01_files.sql
```

`read_csv()` and `read_parquet()` are table functions usable in normal SQL:

```sql
SELECT product_id, sum(quantity * unit_price) AS before_discount
FROM read_parquet('tutorial/data/order_items.parquet')
GROUP BY product_id
ORDER BY product_id;
```

Use `DESCRIBE SELECT ...` to inspect inferred types before trusting arithmetic.
CSV inference is convenient during exploration; production loads need a schema
contract. Parquet carries types and supports column projection and filter
pushdown. The script's mixed-file glob uses `union_by_name` and `all_varchar`
only to inventory files; summing those combined records would mix unrelated
grains. For monthly extracts of **the same entity**, a glob can be useful, but
still check schema changes, missing files, and overlapping delivery windows.
[Parquet reading and writing](https://duckdb.org/docs/2.0/data/parquet/overview).

**Try it:** filter the Parquet query to product 3. Add a completed-order filter
by joining `orders.csv`. Notice that a line file alone cannot determine order
status. A file query does not create a durable copy: replacing a file changes
what a later query reads. Capture immutable input versions for reproducibility.

## 4. Load typed, constrained tables

Run [02_load.sql](sql/02_load.sql). It creates `lab` and uses `COPY` into explicit
types and constraints. Parent tables load before children. The entire reset
and load is in one transaction. `lab.line_sales` is a view at completed order
line grain; its rows are computed when queried.

```sql
CREATE TABLE lab.orders (
    order_id INTEGER PRIMARY KEY,
    customer_id INTEGER NOT NULL REFERENCES lab.customers(customer_id),
    order_date DATE NOT NULL,
    status VARCHAR NOT NULL CHECK (status IN ('Completed', 'Cancelled')),
    channel VARCHAR NOT NULL
);
```

Expected counts: 40 customers, 6 products, 240 orders, 480 lines, 252 payments.
`lab.line_sales` has **460 completed lines**, belonging to **220 orders**.

Choose fixed-point `DECIMAL` for currency inputs. The view explicitly rounds
each line to cents; rounding an invoice total instead can produce a different
answer. Division and presentation percentages here use floating-point results;
if a downstream contract requires a decimal ratio, explicitly cast its final
type and scale. `CREATE TABLE AS SELECT` is convenient for a snapshot, but it
does not inherit source primary and foreign keys. Table constraints are useful
for integrity, with load and index costs; a query over an external file does
not acquire those constraints automatically.
[Constraints](https://duckdb.org/docs/2.0/sql/constraints).

**Try it:** inspect `.schema lab.orders`. In a disposable temp table, compare
loading with `COPY` to creating a table from `read_csv`. Decide where to retain
raw records and which rule violations should prevent promotion to curated data.

## 5. Translate T-SQL deliberately

| Familiar T-SQL | DuckDB example / meaning |
|---|---|
| `SELECT TOP (10) ...` | `SELECT ... ORDER BY ... LIMIT 10` |
| `[Order Detail]` | `"Order Detail"` for identifiers; `'text'` for string literals |
| `ISNULL(x, 0)` | `coalesce(x, 0)` |
| `GETDATE()` | `current_timestamp`; set/understand session time zone |
| `DATEADD(day, 7, d)` | `d + INTERVAL '7 days'`; cast back to DATE if required |
| `DATEDIFF(day, a, b)` | `date_diff('day', a, b)`; validate boundary semantics |
| `TRY_CONVERT(date, x)` | `try_cast(x AS DATE)` |
| `SELECT ... INTO #x` | `CREATE TEMP TABLE x AS SELECT ...` |
| `IDENTITY` | A sequence and `DEFAULT nextval('sequence_name')` when you need generated keys |
| `GO` | CLI `.read` executes scripts; `GO` is not DuckDB SQL |
| `@local_variable` | For reusable SQL, consider CTEs, parameters in your client, or DuckDB variables |
| Filter `ROW_NUMBER()` in an outer CTE | Either the same pattern or `QUALIFY row_number() OVER (...) = 1` |

Inspect behavior instead of assuming a shared spelling means a shared type:

```sql
SELECT 5 / 2 AS fractional_division,       -- 2.5
       5 // 2 AS integer_division,        -- 2
       try_cast('bad-date' AS DATE) AS rejected_date; -- NULL
```

`/` differs from T-SQL integer division. String comparison is case-sensitive by
default; SQL Server behavior depends on collation. DuckDB's unquoted and quoted
identifiers are case-insensitive. Use `||` for concatenation and know its NULL
behavior. Be explicit about casts, sort order, null handling, and time zones
when porting a report. Use `ORDER BY` with a stable tie-breaker whenever row
order matters. These files use DATE values so time-zone conversion does not
affect the exercise.
[SQL quirks](https://duckdb.org/docs/2.0/sql/dialect/sql_quirks),
[SQL dialect reference](https://duckdb.org/docs/2.0/sql/dialect/overview).

## 6. Treat data quality as a load decision

Run [03_quality.sql](sql/03_quality.sql). Raw fields are kept as text, then
`try_cast` produces typed values for validation. The raw values remain available
to explain a failure. A failed cast becomes NULL; it does not establish that
the source value was originally missing.

Expected findings:

- Order `9001` appears twice; neither row is individually malformed.
- Source row 3 references customer 999, which does not exist.
- Row 4 has an invalid date; row 5 lacks a customer; row 6 has an invalid key.
- Row 7 has status `Shipped`, outside the curated table's allowed values.
- Customers 37–40 have no orders, including cancelled orders.

The script reports independent flags, not a mutually exclusive count of bad
rows. Quarantine rejected records with source filename, source key/row, batch,
and reason in a real pipeline. Do not replace invalid dates with today's date
or erase duplicate records before identifying a reliable winning-record rule.

**Try it:** write an acceptance query that requires a valid key, customer, date,
and status, then retains the lowest `source_row` for a duplicate key. Expected:
only order 9001 survives once. Explain why “first row wins” is a teaching choice
that may be unsuitable for real change data.

## 7. Think like an analyst: definitions, denominators, and calendars

Run [04_analytics.sql](sql/04_analytics.sql). The first query calculates monthly
revenue, gross profit, margin, and average order value. Compare its output to
[expected/monthly_revenue.csv](expected/monthly_revenue.csv).

| Month | Completed orders | Revenue | Gross profit |
|---|---:|---:|---:|
| 2025-01 | 58 | 37,030.40 | 16,238.40 |
| 2025-02 | 52 | 34,666.40 | 15,178.40 |
| 2025-03 | 28 | 18,504.20 | 8,112.20 |
| 2025-04 | 27 | 17,344.20 | 7,596.20 |
| 2025-05 | 29 | 18,515.20 | 8,119.20 |
| 2025-06 | 26 | 17,333.20 | 7,589.20 |

The denominator for average order value is distinct orders, not lines. Overall
margin is `sum(profit)/sum(revenue)`, not an unweighted average of line margins.
`NULLIF(denominator,0)` makes an undefined rate NULL instead of an artificial
zero. For a total with no records, decide explicitly whether a zero or missing
value communicates the business state correctly.

The second query builds months with `generate_series`, left joins revenue, and
uses `lag` for month-over-month growth. An explicit `ROWS` frame computes running
revenue. January's growth is NULL because no prior month exists in the series.
July displays a scaffolded zero and -100%, but the source has no July coverage:
an operational report must label or suppress that comparison.

The third query uses `QUALIFY` to select two products per region after ranking.
`row_number` plus a product-id tie-breaker returns exactly two. Use `dense_rank`
if the requirement is to include every product tied at the second revenue rank.

**Try it:** add channel and segment breakdowns. Reconcile each breakdown back
to **143,393.60** total revenue before explaining any pattern. Ask whether a
change reflects volume, price, discounts, product mix, or incomplete coverage.

## 8. Catch join fanout before publishing totals

Run [05_grain.sql](sql/05_grain.sql). An order can have several lines and several
payments. Joining both facts on `order_id` yields `line_count × payment_count`
rows per order. Each payment repeats for every line; each line repeats for
every payment.

The deliberately wrong query produces revenue **163,193.40** and payments
**329,084.00**. The corrected query aggregates each fact to one row per order
before joining: **220** orders, **143,393.60** revenue, **143,393.60** paid,
and **0.00** outstanding. Its full-join exception report returns zero rows.

`SUM(DISTINCT amount)` is not a repair: different legitimate payments can have
the same amount. Identify the target grain, validate key uniqueness, aggregate
each side, and then join. A dimension join can also multiply rows if the
dimension's business key is not unique, especially with slowly changing history.

**Try it:** inspect order 7's line and payment counts, then predict the joined
row count before running the join. Add a missing payment in a temporary copy
and check whether the exception query identifies the order.

## 9. Transactions, change batches, and repeatability

Run [06_transactions.sql](sql/06_transactions.sql). It modifies a TEMP copy so
the financial examples stay reproducible. Order 1 changes to Cancelled inside
a transaction and returns to Completed after rollback. A committed `MERGE`
then leaves order 1 Completed and order 2 Cancelled in that temporary copy.

The change file contains two updates for order 1. `row_number` selects the
latest timestamp and sequence **before** merging. Uniqueness of a merge source
is part of the load contract; a matching target row cannot be updated multiple
times by one MERGE. This example updates existing orders only: an insert would
also need customer, date, and channel validation.
[MERGE](https://duckdb.org/docs/2.0/sql/statements/merge_into).

DuckDB supports ACID transactions and snapshot isolation. Wrap a multi-step
load in `BEGIN TRANSACTION` / `COMMIT` when it must be atomic. Otherwise an
earlier successful statement can remain committed when a later statement fails.
Handle errors and roll back active transactions before proceeding.
[Transaction management](https://duckdb.org/docs/2.0/sql/statements/transactions).

**DBA question:** What happens if you replay the same batch? Status assignments
can be replayable, but adding an amount on each replay usually is not. A real
loader needs batch identity, source version, audit counts, and a defined retry
policy. A regular view reflects later changes; the `sales_snapshot` CTAS table
contains values captured at its creation.

## 10. Read plans with a columnar engine in mind

Run [07_plans.sql](sql/07_plans.sql). It runs `ANALYZE`, inspects a view plan,
then profiles a selective Parquet scan. It also creates and drops a temporary
one-million-row table for a more visible index experiment. Skip that section
on a constrained machine; the base data is intentionally small.

Look for these details:

- `EXPLAIN` shows estimates; `EXPLAIN ANALYZE` actually runs the query and reports
  observed operators/cardinalities. Exercise care when profiling modifying SQL.
- Scan projections should include only required columns; scan filters should
  show predicates pushed down toward the data.
- Joins and aggregations are often hash operators. Compare estimated and actual
  row counts when deciding whether the optimizer understood the data.
- A scan is often a good analytical plan. The Parquet fixture has only one row
  group, so a pushed filter cannot demonstrate skipping many groups.
- In the million-row experiment, ordered `id` supports zonemap skipping before
  an index exists. On the tested installation the lookup scans **1 of 9** row
  groups before indexing and uses an **Index Scan** after indexing. Plans may
  change with versions and settings; inspect your output.
- The broad `GROUP BY customer_id` still scans all million rows. An index on
  `id` offers no shortcut for that aggregate.

DuckDB automatically maintains min/max zonemaps. Ordering data along a common
filter dimension can improve pruning and compression. ART indexes can help
selective lookups; they add memory and write costs and are also used to enforce
primary/unique keys. Start by measuring realistic access patterns.
[Indexing](https://duckdb.org/docs/2.0/guides/performance/indexing).

**Try it:** change the equality lookup to a broad range and inspect the chosen
scan. Do not extrapolate a sub-millisecond local test to production throughput.
Use multiple runs, realistic row counts, consistent settings, and account for
warm caches. This lab demonstrates operators, not a SQL Server benchmark.

## 11. Resource management, metadata, and exports

Run [08_operations.sql](sql/08_operations.sql). It inventories settings, tables,
constraints, database/storage information, and memory. It writes completed lines
to Parquet and monthly revenue to CSV in `tutorial/output/`, then checkpoints.
The exported Parquet should contain **460 rows** and **143,393.60 revenue**.

Use `information_schema` for familiar catalog queries, and `duckdb_*()` table
functions for engine-specific metadata. `PRAGMA storage_info` exposes segments
and compression information; it is useful for understanding storage, not a
replacement for reading actual execution plans.
[Metadata functions](https://duckdb.org/docs/2.0/sql/meta/duckdb_table_functions).

For an optional resource experiment, run the following in a fresh session after
choosing limits appropriate for your machine:

```sql
SET threads = 2;
SET memory_limit = '512MB';
SET temp_directory = 'tutorial/output/spill';
SET max_temp_directory_size = '1GB';
```

Set a spill directory before running spilling workloads. These are demonstration
values, not recommendations for every workload. DuckDB can spill many large
operations, but not every allocation is spillable. The memory limit governs
the buffer manager, **not the process's total RAM**. Reserve disk capacity for
spill and enough RAM for other allocations. Inspect defaults with
`duckdb_settings()`; reapply desired settings when opening a new process.
[Configuration](https://duckdb.org/docs/2.0/configuration/overview),
[Memory limits](https://duckdb.org/docs/2.0/operations_manual/limits),
[Workload tuning](https://duckdb.org/docs/2.0/guides/performance/how_to_tune_workloads).

For the embedded deployment, protect the database, exports, source files, and
credentials using OS/application permissions. SQL that accesses files runs with
the process's access. When building a service, use parameterized values and
design the execution boundary for any user-supplied SQL; connection secrets for
external storage are distinct from a SQL Server-style database role model.
[Security model](https://duckdb.org/docs/2.0/operations_manual/securing_duckdb/overview).

## 12. Checkpoint, backup, and prove the restore

`CHECKPOINT` folds WAL changes into the main database file. It is **not a backup**.
Retain the WAL after an abnormal stop; do not manually delete it as cleanup.
For a straightforward physical copy, stop all processes using the database,
close cleanly, then copy the resulting database file. Do not copy a live main
file by itself and assume you have a consistent recovery image.
[Checkpoint behavior](https://duckdb.org/docs/2.0/sql/statements/checkpoint).

For this lab, run [09_backup.sql](sql/09_backup.sql) in the lab database:

```text
.read tutorial/sql/09_backup.sql
.exit
```

It creates a logical export directory with schema/load SQL and table data in
Parquet. Inspect `tutorial/output/backup/schema.sql` and `load.sql`. To restore,
use your **operating system terminal**:

```sh
duckdb -bail tutorial/output/restored_lab.duckdb < tutorial/sql/10_restore.sql
```

`restored_lab.duckdb` must be new and empty. If it already contains a previous
restore, choose a new filename. For another export, change the destination in
09 and 10 to a fresh backup directory. Do not treat overwriting a directory as
a retention strategy. Import paths in generated load SQL should be reviewed
when moving the backup elsewhere.

Expected restored results: **240 orders**, **460 completed sales lines**, and
**143,393.60 revenue**. Query restored constraints/views as well as table counts.
Export/import covers the database objects/data documented by DuckDB; external
source files, environment settings, extension dependencies, and credentials
need their own inventory. The 2.0 documentation specifically notes that triggers
are not included in export. This lab has none.
[Export/import](https://duckdb.org/docs/2.0/sql/statements/export).

Define RPO/RTO explicitly for a real deployment. This workflow is a backup
snapshot and restore exercise; it does not implement a SQL Server-style
full/differential/log chain or point-in-time restore service. Schedule it,
retain copies separately, and rehearse recovery with the version you plan to run.

Space management is different too: bare `VACUUM` does not reclaim storage.
Checkpointing can reclaim space under documented conditions; neither command
is a guarantee that the OS file becomes smaller.
[VACUUM](https://duckdb.org/docs/2.0/sql/statements/vacuum).

## Practice assignments and answer checks

1. **Profile before loading.** List types, date range, status counts, missing
   values, and duplicate order keys. Expected: 240 unique orders, 220 completed,
   20 cancelled; Jan 1–Jun 29, 2025.
2. **Defend a KPI.** Produce a monthly segment/channel report with distinct
   orders, revenue, and margin. Explain rounding, denominator, and coverage.
   Sum revenue back to 143,393.60. Summing distinct-order counts across overlapping
   categories is not generally safe; know whether your dimensions partition orders.
3. **Build a rejection flow.** Accept one clean row from `dirty_orders.csv` under
   the lesson 6 rule. Keep all rejected rows with reasons, including the duplicate.
4. **Prove a join.** Explain the incorrect totals from lesson 8 and demonstrate
   that each corrected input has at most one row per order before joining.
5. **Read an execution plan.** Identify projection, filter, row groups scanned,
   and whether the selective lookup uses ART. Explain why the aggregate scans.
6. **Recover.** Export, restore into an empty database, and reconcile data plus
   definitions. Record the recovery steps and elapsed time as a miniature runbook.

## Optional automated verification and regeneration

From the repository root:

```sh
python3 tutorial/verify.py
```

This runs all ten SQL scripts in an isolated temporary workspace using your
installed DuckDB CLI, checks quality/transaction outputs, compares SQL revenue
with independently calculated Python Decimal totals from the CSVs, and verifies
the restored catalog and data. It does not connect to your quickstart or lab
database. The million-row plan example is included.

To recreate the supplied source files (overwriting only the tutorial fixtures):

```sh
python3 tutorial/generate_data.py
```

The generator uses Python's standard library and the installed CLI to create
the Parquet copy. `tutorial/output/` is ignored by Git; the small sample inputs
and expected CSV are explicitly included. Your original quickstart data and
database are outside this tutorial's reset and verification flow.
