# KloudKart Database — Technical Decisions Summary

- **Project:** KloudKart Database Repair
- **Date:** 27 November 2026
- **Prepared by:** Project author

## 1. Purpose

This document summarizes the major technical decisions made while repairing and improving the KloudKart PostgreSQL database.

The decisions were guided by the assignment requirements, existing infrastructure constraints and observed data quality.

The detailed rationale and consequences of each decision are recorded in the Architecture Decision Records (ADRs) under `docs/adr/`.

## 2. Decision Summary

| ADR | Decision | Implementation |
|---|---|---|
| ADR-001 | Repair the promotional category hierarchy | Corrected the cycle and missing parent reference |
| ADR-002 | Preserve orphaned transactional records | Created archive and quarantine tables |
| ADR-003 | Introduce automatic ID generation | Added PostgreSQL sequences and column defaults |
| ADR-004 | Use atomic inventory reservation | Implemented conditional stock decrement in `place_order()` |
| ADR-005 | Use recursive category reporting | Implemented recursive low-stock rollups |
| ADR-006 | Enforce inventory movement integrity and direct order traceability | Added inventory foreign keys, indexes and `order_id` linkage |

## 3. Key Technical Decisions

### 3.1 Preserve questionable historical records

The project did not silently delete orphaned orders, order items or inventory movements.

Instead, records were preserved in dedicated archive or quarantine tables before being removed from the active transactional tables.

This protects historical evidence while preventing invalid references from contaminating active reporting and operations.

### 3.2 Use database sequences for generated identifiers

PostgreSQL sequences were introduced for:

- `orders.order_id`
- `order_items.order_item_id`
- `inventory_log.log_id`

The sequences were initialized using the existing maximum identifiers and connected to their respective columns through defaults.

This allows new records to receive identifiers automatically without relying on application-generated IDs.

### 3.3 Make inventory reservation atomic

The `place_order()` function uses a conditional update:

```sql
UPDATE products
SET stock_quantity = stock_quantity - p_quantity
WHERE product_id = p_product_id
  AND stock_quantity >= p_quantity
RETURNING price;
```

The database performs the stock check and decrement as one operation.

If insufficient stock remains, the function refuses the order. The stock update and related inserts execute within the same transaction, so a failed operation does not leave a partial order.

### 3.4 Use recursive SQL for category rollups

The low-stock report uses a recursive common table expression to traverse category descendants.

This avoids hard-coding the number of hierarchy levels and allows the report to work as categories are added or reorganized.

The report uses a configurable low-stock threshold of five units and reports negative stock separately.

### 3.5 Improve inventory auditability

The inventory log now includes a nullable `order_id` column referencing `orders`.

The updated `place_order()` function records the order ID when it creates a sale movement.

The migration also added:

- A foreign key from `inventory_log.product_id` to `products.product_id`.
- A foreign key from `inventory_log.order_id` to `orders.order_id`.
- An index on `(product_id, created_at DESC)`.
- A partial index on non-NULL `order_id` values.

The `order_id` remains nullable because historical inventory movements cannot all be reliably matched to their original orders.

### 3.6 Design customer reporting around recorded order totals

The Monday report uses `orders.total_amount` as the recorded customer spending amount.

It does not calculate customer spending by joining raw order items, which could multiply order totals when an order contains multiple items.

The report:

- Includes every customer, including customers with no qualifying purchases.
- Normalizes order status values.
- Excludes future-dated orders.
- Includes completed, complete and shipped orders.
- Shows spending for the trailing 12 calendar months.
- Produces weekly spending and a cumulative per-customer total.
- Ranks customers and identifies the top 100.

The weekly cumulative total is not reset each Monday.

## 4. Performance Decisions

The project added indexes to support the reporting and inventory workloads.

The Monday report uses a partial covering index on customer ID and order date, including the recorded order total, for qualifying order statuses.

The measured reporting query times on the project environment were:

| Query | Measured time |
|---|---:|
| Customer summary | Approximately 2.73 seconds |
| Weekly cumulative report | Approximately 0.64 seconds |
| Combined report queries | Approximately 3.37 seconds |

These measurements exclude the separate index creation and analysis time. They describe the tested environment, not a universal production performance guarantee.

## 5. Testing Evidence

The following implementation checks were completed:

- Category hierarchy traversal reached all 94 categories.
- The recursive low-stock report returned category-level rollups.
- The `place_order()` function successfully placed an order and refused a request exceeding available stock.
- The supplied, unmodified `race_test.py` passed its concurrency tests on a clean PostgreSQL 17 database.
- The two-buyer, one-unit test passed 25 out of 25 rounds.
- The 400-buyer flash-sale test sold 50 available units, refused 350 requests, and reported zero errors in approximately 3.17 seconds.
- The inventory audit verification confirmed that a new order produced exactly one matching inventory movement with the correct order ID, product ID, quantity change and reason.

The concurrency test was run before the inventory audit upgrade. The later upgrade retained the atomic stock-reservation logic and was separately tested for direct order-to-inventory linkage.

## 6. Known Limitations

- Existing negative stock values remain for investigation.
- Historical inventory movements cannot all be linked to their original orders.
- Some order-item prices are missing or nonpositive.
- Some historical quantities and order totals require business review.
- The project has not established that every migration can be applied from a completely fresh database in the current filename order.
- Performance measurements are specific to the test environment and dataset.

## 7. Conclusion

The technical design prioritizes transaction safety, historical data preservation, recursive reporting and auditability while remaining within the existing PostgreSQL infrastructure.

The ADR documents provide the detailed reasoning behind each major decision. Together, these documents make the implementation easier to review, maintain and extend.