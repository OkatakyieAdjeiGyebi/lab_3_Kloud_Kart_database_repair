-- ============================================================
-- KloudKart: Inventory Audit Verification
-- Purpose: Confirm current active inventory-log integrity
--          before implementing audit improvements.
-- READ-ONLY
-- ============================================================

-- 1. Active inventory log count and missing product references
SELECT
    COUNT(*) AS active_movements,
    COUNT(*) FILTER (
        WHERE p.product_id IS NULL
    ) AS missing_product_references
FROM inventory_log il
LEFT JOIN products p
    ON p.product_id = il.product_id;


-- 2. Confirm archived orphan inventory records
SELECT
    COUNT(*) AS archived_orphan_movements
FROM orphan_inventory_product_archive;


-- 3. Check whether the inventory log has a product foreign key
SELECT
    conname AS constraint_name,
    pg_get_constraintdef(oid) AS definition
FROM pg_constraint
WHERE conrelid = 'inventory_log'::regclass
  AND contype = 'f';


-- 4. Confirm current inventory-log columns
SELECT
    column_name,
    data_type,
    is_nullable
FROM information_schema.columns
WHERE table_name = 'inventory_log'
ORDER BY ordinal_position;