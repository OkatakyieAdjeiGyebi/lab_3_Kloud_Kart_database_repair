# KloudKart Database Repair and Improvement

A PostgreSQL database engineering project focused on data quality, transactional integrity, inventory management, reporting and auditability.

## 1. Project Overview

The KloudKart project investigates and improves an existing PostgreSQL database.

The work addresses several business requirements:

- Prevent overselling when customers compete for limited stock.
- Generate customer spending and weekly cumulative reports.
- Produce low-stock summaries across nested product categories.
- Maintain an inventory movement audit trail.
- Diagnose and preserve problematic historical records.
- Document technical decisions and operational limitations.

The solution uses the existing PostgreSQL environment and does not require a separate database server or additional managed infrastructure.

## 2. Project Structure

```text
M03_Resources/
└── M03_Resources/
    ├── README.md
    ├── docker-compose.yml
    ├── .env.example
    ├── .gitignore
    ├── sql/
    │   ├── migrations/
    │   ├── reports/
    │   ├── diagnostics/
    │   └── verification/
    ├── data/
    │   ├── source/
    │   └── fixtures/
    ├── backups/
    ├── scripts/
    ├── tests/
    └── docs/
        ├── adr/
        └── reports/
```

## 3. Technology

- PostgreSQL 17
- Docker and Docker Compose
- SQL and PL/pgSQL
- Python for the supplied concurrency test

## 4. Environment Setup

### Prerequisites

Install:

- Docker Desktop
- Docker Compose support
- Python 3
- PostgreSQL client tools are optional if using the container's `psql`.

### Environment variables

Copy `.env.example` to `.env` and configure the required database settings.

Do not commit `.env` or real credentials to version control.

The project was tested with:

```text
Database: kloudkart
User: kloudadmin
Host: localhost
Port: 5432
```

The local connection string used during development was:

```text
postgresql://kloudadmin:kloud_dev_password@localhost:5432/kloudkart
```

Use the credentials configured in your own environment rather than assuming these development credentials apply elsewhere.

### Start the database

From the project directory:

```powershell
docker compose up -d
```

Check the container:

```powershell
docker ps
```

Connect to PostgreSQL:

```powershell
docker exec -it kloudkart_postgres psql -U kloudadmin -d kloudkart
```

## 5. Database Changes

The SQL migrations document the database changes made during the project.

They cover:

- Initial schema creation.
- Category hierarchy repair.
- Preservation of orphaned records.
- Automatic identifier generation.
- Atomic order placement.
- Inventory archive repair.
- Inventory audit improvements.

**Important:** Do not execute all migration files blindly against an already repaired database. Some migrations create tables, modify existing records or assume earlier migrations have been applied.

The migration filenames and dependency order must be reviewed before performing a fresh installation. The existing working database should not be rebuilt by rerunning destructive setup scripts.

## 6. Main Database Features

### Atomic order placement

The `place_order()` function:

1. Validates the requested customer, product and quantity.
2. Checks and decrements stock atomically.
3. Creates the order.
4. Creates the order item.
5. Records the inventory movement with its order ID.
6. Returns a clear success or failure result.

Insufficient stock results in an `Out of stock` response without creating a partial order.

### Monday customer report

Location:

```text
sql/reports/monday_report.sql
```

The report includes:

- Total qualifying customer spending.
- Qualifying order count.
- Monthly spending for the trailing 12 calendar months.
- Weekly spending.
- Running cumulative spending by customer.
- Customer ranking and top-100 identification.

The report uses normalized order statuses and recorded order totals.

### Recursive low-stock report

Location:

```text
sql/reports/low_stock_report.sql
```

The report:

- Traverses the category hierarchy recursively.
- Aggregates product counts and stock quantities.
- Identifies low-stock products using a configurable threshold.
- Reports negative stock separately.

The current threshold is five units.

## 7. Diagnostics and Verification

Diagnostic SQL is stored in:

```text
sql/diagnostics/
```

Verification SQL is stored in:

```text
sql/verification/
```

The diagnostics investigate:

- Missing references.
- Inconsistent order statuses.
- Invalid order-item values.
- Inventory movement quality.
- Category hierarchy integrity.
- Reporting data and performance.

The verification scripts check important implementation outcomes.

## 8. Running the Concurrency Test

The supplied test is:

```text
tests/race_test.py
```

Run it from the project environment:

```powershell
python .\tests\race_test.py
```

The test must remain unmodified.

The recorded test results included:

- 25 successful rounds of two buyers competing for one unit.
- A 400-buyer test with 50 units available.
- 50 successful sales, 350 refused requests and zero errors.
- Successful checks for insufficient stock and inventory audit records.

The recorded flash-sale test completed in approximately 2.80 seconds in the tested environment.

## 9. Reports and Documentation

| Location | Contents |
|---|---|
| `docs/adr/` | Architecture Decision Records |
| `docs/reports/` | Saved report outputs and diagnosis |
| `docs/technical-decisions.md` | Summary of major technical choices |
| `docs/business-memo.md` | Business-facing summary |
| `sql/reports/` | Executable reporting queries |
| `sql/diagnostics/` | Data investigation queries |
| `sql/verification/` | Implementation checks |

## 10. Backup

A PostgreSQL custom-format backup was created before the preservation work:

```text
backups/kloudkart_before_preservation.dump
```

This backup is a recovery point from before those preservation changes. It is not a backup of the final repaired database.

For a new backup of the current database:

```powershell
docker exec kloudkart_postgres pg_dump -U kloudadmin -d kloudkart -F c -f /tmp/kloudkart_final.dump
docker cp kloudkart_postgres:/tmp/kloudkart_final.dump .\backups\kloudkart_final.dump
```

Keep backup files in a secure location and confirm that they can be restored before relying on them.

## 11. Known Limitations

- Fourteen products still have negative stock requiring investigation.
- Some historical order-item prices are missing or nonpositive.
- Some unusually large order quantities require business confirmation.
- Some order totals differ from calculable line-item totals.
- Historical inventory movements cannot all be linked to original orders.
- Future-dated records remain in the source data but are excluded from the customer spending reports.
- The recorded performance and concurrency results apply to the tested environment.

## 12. Architecture Decision Records

The following ADRs document the major design decisions:

1. `adr-001.md` — Repair promotional category hierarchy.
2. `adr-002.md` — Preserve orphaned transactional records.
3. `adr-003.md` — Automatic ID generation.
4. `adr-004.md` — Atomic inventory reservation.
5. `adr-005.md` — Recursive category-based low-stock reporting.
6. `adr-006.md` — Inventory movement integrity and direct order traceability.

## 13. Final Notes

This project improves the reliability of KloudKart's existing database while preserving questionable historical information and documenting unresolved data-quality issues.

The implementation, diagnostics, test evidence and decision records are intended to support future maintenance and further development.