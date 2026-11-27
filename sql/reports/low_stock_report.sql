-- ============================================================
-- KloudKart: Recursive Low-Stock Report
-- File: 7_low_stock_report.sql
-- Output: low_stock_report.txt
-- ============================================================

\set low_stock_threshold 5
\pset pager off
\timing on

-- Save all query results to a text file
\o /tmp/low_stock_report.txt

-- 1. Supporting index
CREATE INDEX IF NOT EXISTS products_category_stock_idx
ON products (category_id)
INCLUDE (stock_quantity);

ANALYZE products;


-- 2. Recursive category rollup
WITH RECURSIVE category_tree AS (
    SELECT
        category_id AS root_category_id,
        category_id AS descendant_category_id
    FROM categories

    UNION ALL

    SELECT
        ct.root_category_id,
        child.category_id
    FROM category_tree ct
    JOIN categories child
      ON child.parent_id = ct.descendant_category_id
),
category_stock AS (
    SELECT
        ct.root_category_id AS category_id,
        COUNT(p.product_id) AS products_in_subtree,
        COALESCE(SUM(p.stock_quantity), 0) AS total_stock,
        COUNT(p.product_id) FILTER (
            WHERE p.stock_quantity <= :low_stock_threshold
        ) AS products_at_or_below_threshold,
        COUNT(p.product_id) FILTER (
            WHERE p.stock_quantity < 0
        ) AS products_with_negative_stock
    FROM category_tree ct
    LEFT JOIN products p
      ON p.category_id = ct.descendant_category_id
    GROUP BY ct.root_category_id
)
SELECT
    c.category_id,
    c.category_name,
    cs.products_in_subtree,
    cs.total_stock,
    cs.products_at_or_below_threshold,
    cs.products_with_negative_stock
FROM categories c
JOIN category_stock cs
  ON cs.category_id = c.category_id
ORDER BY
    cs.products_with_negative_stock DESC,
    cs.products_at_or_below_threshold DESC,
    c.category_name;


-- 3. Product-level low-stock list
SELECT
    p.product_id,
    p.product_name,
    c.category_name,
    p.stock_quantity,
    CASE
        WHEN p.stock_quantity < 0 THEN 'CRITICAL: NEGATIVE STOCK'
        WHEN p.stock_quantity = 0 THEN 'OUT OF STOCK'
        ELSE 'LOW STOCK'
    END AS stock_alert
FROM products p
LEFT JOIN categories c
  ON c.category_id = p.category_id
WHERE p.stock_quantity <= :low_stock_threshold
ORDER BY
    p.stock_quantity ASC,
    p.product_name;


-- 4. Dedicated negative-stock exception list
SELECT
    p.product_id,
    p.product_name,
    c.category_name,
    p.stock_quantity
FROM products p
LEFT JOIN categories c
  ON c.category_id = p.category_id
WHERE p.stock_quantity < 0
ORDER BY p.stock_quantity ASC, p.product_name;

-- Stop redirecting output
\o