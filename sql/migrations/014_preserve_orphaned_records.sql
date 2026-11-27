
BEGIN;

-- =========================================================
-- 1. Create preservation tables
-- =========================================================

CREATE TABLE IF NOT EXISTS orphan_order_customer_archive (
    order_id INTEGER PRIMARY KEY,
    original_customer_id INTEGER NOT NULL,
    reason TEXT NOT NULL,
    archived_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS orphan_order_item_quarantine (
    order_item_id INTEGER PRIMARY KEY,
    order_id INTEGER,
    product_id INTEGER,
    quantity INTEGER,
    unit_price NUMERIC(12,2),
    reason TEXT NOT NULL,
    quarantined_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS orphan_inventory_product_archive (
    log_id INTEGER PRIMARY KEY,
    original_product_id INTEGER NOT NULL,
    reason TEXT NOT NULL,
    archived_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- =========================================================
-- 2. Safety checks: confirm the expected source records
-- =========================================================

DO $$
DECLARE
    v_order_orphans INTEGER;
    v_item_orphans INTEGER;
    v_log_orphans INTEGER;
    v_existing_archives INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_order_orphans
    FROM orders o
    WHERE o.customer_id IS NOT NULL
      AND NOT EXISTS (
          SELECT 1
          FROM customers c
          WHERE c.customer_id = o.customer_id
      );

    SELECT COUNT(*) INTO v_item_orphans
    FROM order_items oi
    WHERE oi.order_id IS NOT NULL
      AND NOT EXISTS (
          SELECT 1
          FROM orders o
          WHERE o.order_id = oi.order_id
      );

    SELECT COUNT(*) INTO v_log_orphans
    FROM inventory_log il
    WHERE il.product_id IS NOT NULL
      AND NOT EXISTS (
          SELECT 1
          FROM products p
          WHERE p.product_id = il.product_id
      );

    SELECT
        (SELECT COUNT(*) FROM orphan_order_customer_archive) +
        (SELECT COUNT(*) FROM orphan_order_item_quarantine) +
        (SELECT COUNT(*) FROM orphan_inventory_product_archive)
    INTO v_existing_archives;

    IF v_order_orphans <> 210
       OR v_item_orphans <> 692
       OR v_log_orphans <> 120 THEN
        RAISE EXCEPTION
            'Safety check failed. Current orphan counts: orders=%, items=%, logs=%',
            v_order_orphans, v_item_orphans, v_log_orphans;
    END IF;

    IF v_existing_archives <> 0 THEN
        RAISE EXCEPTION
            'Preservation tables are not empty. Stopping to avoid duplicate or conflicting work.';
    END IF;
END $$;

-- =========================================================
-- 3. Archive orders with missing customers
-- =========================================================

INSERT INTO orphan_order_customer_archive (
    order_id,
    original_customer_id,
    reason
)
SELECT
    o.order_id,
    o.customer_id,
    'Original customer record does not exist'
FROM orders o
WHERE o.customer_id IS NOT NULL
  AND NOT EXISTS (
      SELECT 1
      FROM customers c
      WHERE c.customer_id = o.customer_id
  );

UPDATE orders o
SET customer_id = NULL
FROM orphan_order_customer_archive a
WHERE o.order_id = a.order_id
  AND o.customer_id = a.original_customer_id;



-- =========================================================
-- 4. Quarantine order items with missing parent orders
-- =========================================================

INSERT INTO orphan_order_item_quarantine (
    order_item_id,
    order_id,
    product_id,
    quantity,
    unit_price,
    reason
)
SELECT
    oi.order_item_id,
    oi.order_id,
    oi.product_id,
    oi.quantity,
    oi.unit_price,
    'Original parent order does not exist'
FROM order_items oi
WHERE oi.order_id IS NOT NULL
  AND NOT EXISTS (
      SELECT 1
      FROM orders o
      WHERE o.order_id = oi.order_id
  );

-- Verify that every source row was copied accurately.
DO $$
DECLARE
    v_mismatches INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_mismatches
    FROM order_items oi
    JOIN orphan_order_item_quarantine q
      ON q.order_item_id = oi.order_item_id
    WHERE ROW(oi.order_id, oi.product_id, oi.quantity, oi.unit_price)
       IS DISTINCT FROM
          ROW(q.order_id, q.product_id, q.quantity, q.unit_price);

    IF v_mismatches <> 0 THEN
        RAISE EXCEPTION
            'Quarantine copy validation failed: % mismatched rows',
            v_mismatches;
    END IF;
END $$;

-- Delete only records that have been copied into quarantine.
DELETE FROM order_items oi
USING orphan_order_item_quarantine q
WHERE oi.order_item_id = q.order_item_id;


-- =========================================================
-- 5. Archive inventory logs with missing products
-- =========================================================

INSERT INTO orphan_inventory_product_archive (
    log_id,
    original_product_id,
    reason
)
SELECT
    il.log_id,
    il.product_id,
    'Original product record does not exist'
FROM inventory_log il
WHERE il.product_id IS NOT NULL
  AND NOT EXISTS (
      SELECT 1
      FROM products p
      WHERE p.product_id = il.product_id
  );

UPDATE inventory_log il
SET product_id = NULL
FROM orphan_inventory_product_archive a
WHERE il.log_id = a.log_id
  AND il.product_id = a.original_product_id;


-- =========================================================
-- 6. Final validation
-- =========================================================

DO $$
DECLARE
    v_order_archive INTEGER;
    v_item_quarantine INTEGER;
    v_log_archive INTEGER;
    v_remaining_orphans INTEGER;
    v_unpreserved_orders INTEGER;
    v_unpreserved_logs INTEGER;
    v_active_quarantined INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_order_archive
    FROM orphan_order_customer_archive;

    SELECT COUNT(*) INTO v_item_quarantine
    FROM orphan_order_item_quarantine;

    SELECT COUNT(*) INTO v_log_archive
    FROM orphan_inventory_product_archive;

    SELECT
        (SELECT COUNT(*)
         FROM orders o
         WHERE o.customer_id IS NOT NULL
           AND NOT EXISTS (
               SELECT 1 FROM customers c
               WHERE c.customer_id = o.customer_id
           ))
        +
        (SELECT COUNT(*)
         FROM order_items oi
         WHERE oi.order_id IS NOT NULL
           AND NOT EXISTS (
               SELECT 1 FROM orders o
               WHERE o.order_id = oi.order_id
           ))
        +
        (SELECT COUNT(*)
         FROM inventory_log il
         WHERE il.product_id IS NOT NULL
           AND NOT EXISTS (
               SELECT 1 FROM products p
               WHERE p.product_id = il.product_id
           ))
    INTO v_remaining_orphans;

    SELECT COUNT(*) INTO v_unpreserved_orders
    FROM orphan_order_customer_archive a
    LEFT JOIN orders o ON o.order_id = a.order_id
    WHERE o.order_id IS NULL
       OR o.customer_id IS NOT NULL;

    SELECT COUNT(*) INTO v_unpreserved_logs
    FROM orphan_inventory_product_archive a
    LEFT JOIN inventory_log il ON il.log_id = a.log_id
    WHERE il.log_id IS NULL
       OR il.product_id IS NOT NULL;

    SELECT COUNT(*) INTO v_active_quarantined
    FROM order_items oi
    JOIN orphan_order_item_quarantine q
      ON q.order_item_id = oi.order_item_id;

    IF v_order_archive <> 210
       OR v_item_quarantine <> 692
       OR v_log_archive <> 120
       OR v_remaining_orphans <> 0
       OR v_unpreserved_orders <> 0
       OR v_unpreserved_logs <> 0
       OR v_active_quarantined <> 0 THEN
        RAISE EXCEPTION
            'Final validation failed. Archives: orders=%, items=%, logs=%. Remaining orphans=%. Unpreserved orders=%, logs=%. Active quarantined items=%',
            v_order_archive, v_item_quarantine, v_log_archive,
            v_remaining_orphans, v_unpreserved_orders,
            v_unpreserved_logs, v_active_quarantined;
    END IF;
END $$;

COMMIT;
