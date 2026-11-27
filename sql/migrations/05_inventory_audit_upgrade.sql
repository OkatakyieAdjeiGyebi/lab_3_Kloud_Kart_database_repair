
-- ============================================================
-- KloudKart: Inventory Audit Upgrade
-- File: 13_inventory_audit_upgrade.sql
--
-- Purpose:
--   Strengthen inventory movement integrity and link new
--   sale movements directly to their originating orders.
--
-- Historical movements retain NULL order_id because their
-- original order references cannot reliably be reconstructed.
-- ============================================================

BEGIN;

-- 1. Add direct order reference.
ALTER TABLE inventory_log
    ADD COLUMN IF NOT EXISTS order_id INTEGER;

-- 2. Enforce product and order references.
ALTER TABLE inventory_log
    ADD CONSTRAINT inventory_log_product_fk
    FOREIGN KEY (product_id)
    REFERENCES products(product_id);

ALTER TABLE inventory_log
    ADD CONSTRAINT inventory_log_order_fk
    FOREIGN KEY (order_id)
    REFERENCES orders(order_id)
    ON DELETE SET NULL;

-- 3. Add indexes for audit queries.
CREATE INDEX IF NOT EXISTS inventory_log_product_date_idx
    ON inventory_log (product_id, created_at DESC);

CREATE INDEX IF NOT EXISTS inventory_log_order_idx
    ON inventory_log (order_id)
    WHERE order_id IS NOT NULL;

-- 4. Update order placement to include direct audit linkage.
CREATE OR REPLACE FUNCTION public.place_order(
    p_customer_id BIGINT,
    p_product_id BIGINT,
    p_quantity INTEGER
)
RETURNS TABLE(success BOOLEAN, order_id BIGINT, message TEXT)
LANGUAGE plpgsql
AS $function$
DECLARE
    v_order_id BIGINT;
    v_unit_price products.price%TYPE;
    v_product_exists BOOLEAN;
BEGIN

    -- 1. Validate quantity.
    IF p_quantity IS NULL OR p_quantity <= 0 THEN
        RETURN QUERY
        SELECT FALSE, NULL::BIGINT,
               'Quantity must be greater than zero'::TEXT;
        RETURN;
    END IF;

    -- 2. Validate customer ID.
    IF p_customer_id IS NULL OR p_customer_id <= 0
       OR p_customer_id > 2147483647 THEN
        RETURN QUERY
        SELECT FALSE, NULL::BIGINT, 'Invalid customer ID'::TEXT;
        RETURN;
    END IF;

    -- 3. Validate product ID.
    IF p_product_id IS NULL OR p_product_id <= 0
       OR p_product_id > 2147483647 THEN
        RETURN QUERY
        SELECT FALSE, NULL::BIGINT, 'Invalid product ID'::TEXT;
        RETURN;
    END IF;

    -- 4. Confirm customer exists.
    IF NOT EXISTS (
        SELECT 1
        FROM customers c
        WHERE c.customer_id = p_customer_id
    ) THEN
        RETURN QUERY
        SELECT FALSE, NULL::BIGINT, 'Customer not found'::TEXT;
        RETURN;
    END IF;

    -- 5. Atomically reserve stock.
    UPDATE products AS p
    SET stock_quantity = p.stock_quantity - p_quantity
    WHERE p.product_id = p_product_id
      AND p.stock_quantity >= p_quantity
    RETURNING p.price INTO v_unit_price;

    -- 6. Handle missing product or insufficient stock.
    IF NOT FOUND THEN
        SELECT EXISTS (
            SELECT 1
            FROM products p
            WHERE p.product_id = p_product_id
        )
        INTO v_product_exists;

        IF NOT v_product_exists THEN
            RETURN QUERY
            SELECT FALSE, NULL::BIGINT, 'Product not found'::TEXT;
        ELSE
            RETURN QUERY
            SELECT FALSE, NULL::BIGINT, 'Out of stock'::TEXT;
        END IF;

        RETURN;
    END IF;

    -- 7. Validate price.
    IF v_unit_price IS NULL OR v_unit_price <= 0 THEN
        RAISE EXCEPTION 'Product has an invalid selling price';
    END IF;

    -- 8. Create order.
    INSERT INTO orders (
        customer_id,
        order_date,
        status,
        total_amount
    )
    VALUES (
        p_customer_id::INTEGER,
        CURRENT_TIMESTAMP,
        'completed',
        v_unit_price * p_quantity
    )
    RETURNING orders.order_id INTO v_order_id;

    -- 9. Create order item.
    INSERT INTO order_items (
        order_id,
        product_id,
        quantity,
        unit_price
    )
    VALUES (
        v_order_id::INTEGER,
        p_product_id::INTEGER,
        p_quantity,
        v_unit_price
    );

    -- 10. Record movement with direct order linkage.
    INSERT INTO inventory_log (
        product_id,
        order_id,
        change_qty,
        reason,
        created_at,
        note
    )
    VALUES (
        p_product_id::INTEGER,
        v_order_id::INTEGER,
        -p_quantity,
        'sale',
        CURRENT_TIMESTAMP,
        'Order ID: ' || v_order_id
    );

    -- 11. Return successful order.
    RETURN QUERY
    SELECT TRUE, v_order_id,
           'Order placed successfully'::TEXT;

END;
$function$;

COMMIT;

-- 12. Verify new schema.
SELECT
    column_name,
    data_type,
    is_nullable
FROM information_schema.columns
WHERE table_name = 'inventory_log'
ORDER BY ordinal_position;

-- 13. Verify foreign keys.
SELECT
    conname,
    pg_get_constraintdef(oid)
FROM pg_constraint
WHERE conrelid = 'inventory_log'::regclass
  AND contype = 'f'
ORDER BY conname;

-- 14. Verify indexes.
SELECT indexname, indexdef
FROM pg_indexes
WHERE tablename = 'inventory_log'
ORDER BY indexname;
