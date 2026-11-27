-- ============================================================
-- KloudKart: Monday Reporting Diagnosis
-- File: monday_report_diagnosis.sql
--
-- Purpose:
--   Inspect reporting data, order statuses, date coverage,
--   and available indexes before designing the report.
--
-- This file is READ-ONLY. It does not modify database records.
-- ============================================================


-- 1. Current row counts for reporting tables
SELECT
    'customers' AS table_name,
    COUNT(*) AS row_count
FROM customers

UNION ALL

SELECT 'orders', COUNT(*) FROM orders

UNION ALL

SELECT 'order_items', COUNT(*) FROM order_items;


-- 2. Inspect all order status variations
-- LOWER and TRIM expose spelling and formatting variations.
SELECT
    status AS original_status,
    LOWER(TRIM(status)) AS normalized_status,
    COUNT(*) AS order_count,
    ROUND(SUM(total_amount), 2) AS recorded_order_value,
    MIN(order_date) AS earliest_order,
    MAX(order_date) AS latest_order
FROM orders
GROUP BY status, LOWER(TRIM(status))
ORDER BY order_count DESC;


-- 3. Inspect order date coverage
SELECT
    MIN(order_date) AS earliest_order_date,
    MAX(order_date) AS latest_order_date,
    COUNT(*) FILTER (
        WHERE order_date >= CURRENT_TIMESTAMP - INTERVAL '12 months'
          AND order_date <= CURRENT_TIMESTAMP
    ) AS orders_in_trailing_12_months,
    COUNT(*) FILTER (
        WHERE order_date > CURRENT_TIMESTAMP
    ) AS future_dated_orders
FROM orders;


-- 4. Inspect monthly order volume and recorded value
SELECT
    DATE_TRUNC('month', order_date)::DATE AS order_month,
    COUNT(*) AS order_count,
    ROUND(SUM(total_amount), 2) AS recorded_order_value
FROM orders
WHERE order_date >= DATE_TRUNC('month', CURRENT_DATE) - INTERVAL '11 months'
  AND order_date < DATE_TRUNC('month', CURRENT_DATE) + INTERVAL '1 month'
GROUP BY DATE_TRUNC('month', order_date)
ORDER BY order_month;


-- 5. Inspect order item data quality
SELECT
    COUNT(*) AS total_order_items,
    COUNT(*) FILTER (WHERE quantity IS NULL) AS null_quantities,
    COUNT(*) FILTER (WHERE quantity <= 0) AS nonpositive_quantities,
    COUNT(*) FILTER (WHERE unit_price IS NULL) AS null_unit_prices,
    COUNT(*) FILTER (WHERE unit_price <= 0) AS nonpositive_unit_prices,
    ROUND(
        SUM(quantity * unit_price) FILTER (
            WHERE quantity IS NOT NULL
              AND unit_price IS NOT NULL
        ),
        2
    ) AS calculable_line_value
FROM order_items;


-- 6. Inspect monthly line-item value
-- This is separate from orders.total_amount.
SELECT
    DATE_TRUNC('month', o.order_date)::DATE AS order_month,
    COUNT(DISTINCT o.order_id) AS order_count,
    COUNT(oi.order_item_id) AS item_count,
    ROUND(
        SUM(oi.quantity * oi.unit_price),
        2
    ) AS line_item_value
FROM orders o
JOIN order_items oi
    ON oi.order_id = o.order_id
WHERE o.order_date >= DATE_TRUNC('month', CURRENT_DATE) - INTERVAL '11 months'
  AND o.order_date < DATE_TRUNC('month', CURRENT_DATE) + INTERVAL '1 month'
GROUP BY DATE_TRUNC('month', o.order_date)
ORDER BY order_month;


-- 7. Inspect existing indexes on reporting tables
SELECT
    tablename,
    indexname,
    indexdef
FROM pg_indexes
WHERE schemaname = 'public'
  AND tablename IN ('customers', 'orders', 'order_items')
ORDER BY tablename, indexname;


-- 8. Inspect table sizes
SELECT
    relname AS table_name,
    pg_size_pretty(pg_total_relation_size(oid)) AS total_size,
    pg_size_pretty(pg_relation_size(oid)) AS table_size,
    pg_size_pretty(
        pg_total_relation_size(oid) - pg_relation_size(oid)
    ) AS indexes_and_other
FROM pg_class
WHERE relkind = 'r'
  AND relname IN ('customers', 'orders', 'order_items')
ORDER BY relname;


-- 9. Inspect order-to-customer and order-to-item coverage
SELECT
    COUNT(*) AS total_orders,
    COUNT(*) FILTER (WHERE customer_id IS NULL) AS null_customer_ids,
    COUNT(*) FILTER (
        WHERE NOT EXISTS (
            SELECT 1
            FROM customers c
            WHERE c.customer_id = orders.customer_id
        )
    ) AS orders_without_matching_customers,
    COUNT(*) FILTER (
        WHERE NOT EXISTS (
            SELECT 1
            FROM order_items oi
            WHERE oi.order_id = orders.order_id
        )
    ) AS orders_without_items
FROM orders;


-- 10. Compare recorded order totals with calculable item totals
-- Differences may reflect discounts, taxes, refunds, or data issues.
-- They are not automatically errors.
SELECT
    COUNT(*) AS comparable_orders,
    COUNT(*) FILTER (
        WHERE ABS(
            o.total_amount - item_totals.calculated_total
        ) > 0.01
    ) AS orders_with_total_differences,
    ROUND(
        AVG(
            ABS(o.total_amount - item_totals.calculated_total)
        ),
        2
    ) AS average_absolute_difference,
    ROUND(
        MAX(
            ABS(o.total_amount - item_totals.calculated_total)
        ),
        2
    ) AS largest_absolute_difference
FROM orders o
JOIN (
    SELECT
        order_id,
        SUM(quantity * unit_price) AS calculated_total
    FROM order_items
    WHERE quantity IS NOT NULL
      AND unit_price IS NOT NULL
    GROUP BY order_id
) item_totals
    ON item_totals.order_id = o.order_id
WHERE o.total_amount IS NOT NULL;