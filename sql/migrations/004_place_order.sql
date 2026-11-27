-- ============================================================
-- KloudKart: Concurrency-safe order placement
-- File: place_order.sql
--
-- Purpose:
--   1. Prevent inventory overselling.
--   2. Create an order and its order item.
--   3. Record the inventory movement.
--   4. Keep all operations in one transaction.
--
-- Required function contract:
--   place_order(bigint, bigint, integer)
--   RETURNS TABLE(success boolean, order_id bigint, message text)
-- ============================================================

CREATE OR REPLACE FUNCTION place_order(
    p_customer_id BIGINT,
    p_product_id BIGINT,
    p_quantity INTEGER
)
RETURNS TABLE(
    success BOOLEAN,
    order_id BIGINT,
    message TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_order_id BIGINT;
    v_unit_price products.price%TYPE;
    v_product_exists BOOLEAN;
BEGIN

    -- 1. Validate the requested quantity.
    IF p_quantity IS NULL OR p_quantity <= 0 THEN
        RETURN QUERY
        SELECT FALSE, NULL::BIGINT, 'Quantity must be greater than zero'::TEXT;
        RETURN;
    END IF;

    -- 2. Validate IDs against the integer column types.
    IF p_customer_id IS NULL OR p_customer_id <= 0
       OR p_customer_id > 2147483647 THEN
        RETURN QUERY
        SELECT FALSE, NULL::BIGINT, 'Invalid customer ID'::TEXT;
        RETURN;
    END IF;

    IF p_product_id IS NULL OR p_product_id <= 0
       OR p_product_id > 2147483647 THEN
        RETURN QUERY
        SELECT FALSE, NULL::BIGINT, 'Invalid product ID'::TEXT;
        RETURN;
    END IF;

    -- 3. Confirm that the customer exists.
    IF NOT EXISTS (
        SELECT 1
        FROM customers c
        WHERE c.customer_id = p_customer_id
    ) THEN
        RETURN QUERY
        SELECT FALSE, NULL::BIGINT, 'Customer not found'::TEXT;
        RETURN;
    END IF;

    -- 4. Atomically reserve the requested stock.
    -- PostgreSQL obtains a row-level lock during this UPDATE.
    UPDATE products AS p
    SET stock_quantity = p.stock_quantity - p_quantity
    WHERE p.product_id = p_product_id
      AND p.stock_quantity >= p_quantity
    RETURNING p.price INTO v_unit_price;

    -- 5. Handle a missing product or insufficient stock.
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

    -- 6. Protect against invalid product prices.
    -- Raising an exception rolls back the stock deduction.
    IF v_unit_price IS NULL OR v_unit_price <= 0 THEN
        RAISE EXCEPTION 'Product has an invalid selling price';
    END IF;

    -- 7. Create the order.
    -- The sequence generates order_id automatically.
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

    -- 8. Create the order item.
    -- The sequence generates order_item_id automatically.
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

    -- 9. Record the inventory movement.
    -- Negative change_qty represents stock leaving inventory.
    INSERT INTO inventory_log (
        product_id,
        change_qty,
        reason,
        created_at,
        note
    )
    VALUES (
        p_product_id::INTEGER,
        -p_quantity,
        'sale',
        CURRENT_TIMESTAMP,
        'Order ID: ' || v_order_id
    );

    -- 10. Return the successful order.
    RETURN QUERY
    SELECT TRUE, v_order_id, 'Order placed successfully'::TEXT;

END;
$$;