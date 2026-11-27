-- ============================================================
-- KloudKart: Inventory Audit Trail Diagnosis
-- File: 9_inventory_audit_diagnosis.sql
--
-- Purpose:
--   Inspect inventory movement records and identify gaps
--   before implementing additional audit protections.
--
-- This file is READ-ONLY.
-- Output: inventory_audit_diagnosis.txt
-- ============================================================

\pset pager off
\timing on
\o /tmp/inventory_audit_diagnosis.txt

-- 1. Inventory log structure
SELECT
    column_name,
    data_type,
    is_nullable,
    column_default
FROM information_schema.columns
WHERE table_name = 'inventory_log'
ORDER BY ordinal_position;


-- 2. Inventory log constraints and indexes
SELECT
    conname AS constraint_name,
    contype AS constraint_type,
    pg_get_constraintdef(oid) AS definition
FROM pg_constraint
WHERE conrelid = 'inventory_log'::regclass;

SELECT
    indexname,
    indexdef
FROM pg_indexes
WHERE tablename = 'inventory_log';


-- 3. Overall inventory movement statistics
SELECT
    COUNT(*) AS total_movements,
    COUNT(*) FILTER (WHERE change_qty > 0) AS increases,
    COUNT(*) FILTER (WHERE change_qty < 0) AS decreases,
    COUNT(*) FILTER (WHERE change_qty = 0) AS zero_movements,
    COUNT(*) FILTER (WHERE change_qty IS NULL) AS missing_quantities,
    COUNT(*) FILTER (WHERE product_id IS NULL) AS missing_product_ids,
    MIN(created_at) AS earliest_movement,
    MAX(created_at) AS latest_movement
FROM inventory_log;


-- 4. Movement reasons and directions
SELECT
    LOWER(BTRIM(reason)) AS normalized_reason,
    CASE
        WHEN change_qty > 0 THEN 'Increase'
        WHEN change_qty < 0 THEN 'Decrease'
        WHEN change_qty = 0 THEN 'Zero movement'
        ELSE 'Missing quantity'
    END AS movement_direction,
    COUNT(*) AS movement_count,
    SUM(change_qty) AS net_quantity_change
FROM inventory_log
GROUP BY
    LOWER(BTRIM(reason)),
    movement_direction
ORDER BY normalized_reason, movement_direction;


-- 5. Inspect notes and their completeness
SELECT
    CASE
        WHEN note IS NULL OR BTRIM(note) = '' THEN 'Missing note'
        WHEN note ILIKE '%Order ID:%' THEN 'Contains order reference'
        ELSE 'Other note'
    END AS note_type,
    COUNT(*) AS movement_count
FROM inventory_log
GROUP BY note_type
ORDER BY movement_count DESC;


-- 6. Inspect recent sales movements
SELECT
    log_id,
    product_id,
    change_qty,
    reason,
    created_at,
    note
FROM inventory_log
WHERE LOWER(BTRIM(reason)) = 'sale'
ORDER BY created_at DESC
LIMIT 30;


-- 7. Check whether sales movements contain parseable order references
SELECT
    COUNT(*) AS sale_movements,
    COUNT(*) FILTER (
        WHERE note ~* 'Order ID:[[:space:]]*[0-9]+'
    ) AS movements_with_order_reference,
    COUNT(*) FILTER (
        WHERE note IS NULL OR BTRIM(note) = ''
    ) AS movements_without_note
FROM inventory_log
WHERE LOWER(BTRIM(reason)) = 'sale';


-- 8. Check for future-dated movements
SELECT
    log_id,
    product_id,
    change_qty,
    reason,
    created_at,
    note
FROM inventory_log
WHERE created_at > CURRENT_TIMESTAMP
ORDER BY created_at;


-- 9. Inspect repeated identical movement records
SELECT
    product_id,
    change_qty,
    LOWER(BTRIM(reason)) AS normalized_reason,
    created_at,
    COUNT(*) AS matching_records
FROM inventory_log
GROUP BY
    product_id,
    change_qty,
    LOWER(BTRIM(reason)),
    created_at
HAVING COUNT(*) > 1
ORDER BY matching_records DESC
LIMIT 30;


-- 10. Inventory movement volume by reason
SELECT
    LOWER(BTRIM(reason)) AS reason,
    COUNT(*) AS movement_count,
    COUNT(DISTINCT product_id) AS affected_products,
    SUM(change_qty) AS net_quantity_change
FROM inventory_log
GROUP BY LOWER(BTRIM(reason))
ORDER BY movement_count DESC;

\o