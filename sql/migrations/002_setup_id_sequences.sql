

-- Purpose:
-- Add automatic, concurrency-safe ID generation to the three
-- transactional tables without changing existing records.
--
-- Existing IDs are preserved. Each sequence starts from the
-- current maximum ID, so the next generated ID is max + 1.

BEGIN;

-- 1. Create sequences
CREATE SEQUENCE orders_order_id_seq AS INTEGER;

CREATE SEQUENCE order_items_order_item_id_seq AS INTEGER;

CREATE SEQUENCE inventory_log_log_id_seq AS INTEGER;


-- 2. Initialise sequences using existing maximum IDs
-- setval(..., true) means the next nextval() returns max_id + 1.

SELECT setval(
    'orders_order_id_seq',
    (SELECT MAX(order_id) FROM orders),
    true
);

SELECT setval(
    'order_items_order_item_id_seq',
    (SELECT MAX(order_item_id) FROM order_items),
    true
);

SELECT setval(
    'inventory_log_log_id_seq',
    (SELECT MAX(log_id) FROM inventory_log),
    true
);


-- 3. Attach sequences as column defaults
ALTER TABLE orders
    ALTER COLUMN order_id
    SET DEFAULT nextval('orders_order_id_seq');

ALTER TABLE order_items
    ALTER COLUMN order_item_id
    SET DEFAULT nextval('order_items_order_item_id_seq');

ALTER TABLE inventory_log
    ALTER COLUMN log_id
    SET DEFAULT nextval('inventory_log_log_id_seq');


-- 4. Associate each sequence with its owning column
ALTER SEQUENCE orders_order_id_seq
    OWNED BY orders.order_id;

ALTER SEQUENCE order_items_order_item_id_seq
    OWNED BY order_items.order_item_id;

ALTER SEQUENCE inventory_log_log_id_seq
    OWNED BY inventory_log.log_id;

COMMIT;