
-- ============================================================
-- KloudKart: Repair Inventory Archive
-- Purpose: Preserve complete historical movement details
--          before removing orphaned records from active log.
-- ============================================================

BEGIN;

-- 1. Expand archive to preserve the original movement details
ALTER TABLE orphan_inventory_product_archive
    ADD COLUMN IF NOT EXISTS original_change_qty INTEGER,
    ADD COLUMN IF NOT EXISTS original_reason TEXT,
    ADD COLUMN IF NOT EXISTS original_created_at TIMESTAMP,
    ADD COLUMN IF NOT EXISTS original_note TEXT;

-- 2. Copy original movement details into the archive
UPDATE orphan_inventory_product_archive a
SET
    original_change_qty = il.change_qty,
    original_reason = il.reason,
    original_created_at = il.created_at,
    original_note = il.note
FROM inventory_log il
WHERE il.log_id = a.log_id
  AND il.product_id IS NULL;

-- 3. Verify the archive before deleting anything
DO $$
DECLARE
    v_archive_count INTEGER;
    v_complete_count INTEGER;
    v_mismatch_count INTEGER;
BEGIN
    SELECT COUNT(*)
    INTO v_archive_count
    FROM orphan_inventory_product_archive;

    SELECT COUNT(*)
    INTO v_complete_count
    FROM orphan_inventory_product_archive
    WHERE original_change_qty IS NOT NULL
      AND original_reason IS NOT NULL
      AND original_created_at IS NOT NULL;

    SELECT COUNT(*)
    INTO v_mismatch_count
    FROM orphan_inventory_product_archive a
    JOIN inventory_log il ON il.log_id = a.log_id
    WHERE il.product_id IS NOT NULL
       OR a.original_change_qty IS DISTINCT FROM il.change_qty
       OR a.original_reason IS DISTINCT FROM il.reason
       OR a.original_created_at IS DISTINCT FROM il.created_at
       OR a.original_note IS DISTINCT FROM il.note;

    IF v_archive_count <> 120
       OR v_complete_count <> 120
       OR v_mismatch_count <> 0 THEN
        RAISE EXCEPTION
            'Archive verification failed: archive %, complete %, mismatches %',
            v_archive_count, v_complete_count, v_mismatch_count;
    END IF;
END $$;

-- 4. Remove only the archived orphan records
DELETE FROM inventory_log il
USING orphan_inventory_product_archive a
WHERE il.log_id = a.log_id
  AND il.product_id IS NULL;

-- 5. Verify active inventory integrity
DO $$
DECLARE
    v_remaining INTEGER;
    v_deleted INTEGER;
BEGIN
    SELECT COUNT(*)
    INTO v_remaining
    FROM inventory_log il
    LEFT JOIN products p ON p.product_id = il.product_id
    WHERE p.product_id IS NULL;

    SELECT COUNT(*)
    INTO v_deleted
    FROM orphan_inventory_product_archive a
    WHERE NOT EXISTS (
        SELECT 1
        FROM inventory_log il
        WHERE il.log_id = a.log_id
    );

    IF v_remaining <> 0 OR v_deleted <> 120 THEN
        RAISE EXCEPTION
            'Final verification failed: remaining orphans %, archived records removed %',
            v_remaining, v_deleted;
    END IF;
END $$;

COMMIT;

-- 6. Final verification
SELECT
    (SELECT COUNT(*) FROM inventory_log) AS active_movements,
    (SELECT COUNT(*) FROM orphan_inventory_product_archive)
        AS archived_movements,
    (
        SELECT COUNT(*)
        FROM inventory_log il
        LEFT JOIN products p ON p.product_id = il.product_id
        WHERE p.product_id IS NULL
    ) AS remaining_orphans;
