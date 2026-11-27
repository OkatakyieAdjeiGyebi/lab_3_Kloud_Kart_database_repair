
-- ============================================================
-- KloudKart: Low-Stock and Category Diagnosis
-- File: 7_low_stock_diagnosis.sql
--
-- Purpose:
--   Inspect inventory levels and category hierarchy before
--   designing the recursive low-stock report.
--
-- This file is READ-ONLY.
-- ============================================================


-- 1. Overall inventory health
SELECT
    COUNT(*) AS total_products,
    COUNT(*) FILTER (WHERE stock_quantity < 0) AS negative_stock,
    COUNT(*) FILTER (WHERE stock_quantity = 0) AS out_of_stock,
    COUNT(*) FILTER (WHERE stock_quantity > 0) AS in_stock,
    MIN(stock_quantity) AS minimum_stock,
    MAX(stock_quantity) AS maximum_stock,
    ROUND(AVG(stock_quantity), 2) AS average_stock
FROM products;


-- 2. Compare possible low-stock thresholds
SELECT
    COUNT(*) FILTER (WHERE stock_quantity <= 1) AS stock_at_most_1,
    COUNT(*) FILTER (WHERE stock_quantity <= 3) AS stock_at_most_3,
    COUNT(*) FILTER (WHERE stock_quantity <= 5) AS stock_at_most_5,
    COUNT(*) FILTER (WHERE stock_quantity <= 10) AS stock_at_most_10,
    COUNT(*) FILTER (WHERE stock_quantity <= 20) AS stock_at_most_20
FROM products;


-- 3. Distribution of stock quantities
-- 3. Products grouped into stock bands
WITH stock_bands AS (
    SELECT
        CASE
            WHEN stock_quantity < 0 THEN 'Negative'
            WHEN stock_quantity = 0 THEN 'Zero'
            WHEN stock_quantity BETWEEN 1 AND 5 THEN '1-5'
            WHEN stock_quantity BETWEEN 6 AND 10 THEN '6-10'
            WHEN stock_quantity BETWEEN 11 AND 20 THEN '11-20'
            ELSE 'Above 20'
        END AS stock_band
    FROM products
)
SELECT
    stock_band,
    COUNT(*) AS product_count
FROM stock_bands
GROUP BY stock_band
ORDER BY
    CASE stock_band
        WHEN 'Negative' THEN 1
        WHEN 'Zero' THEN 2
        WHEN '1-5' THEN 3
        WHEN '6-10' THEN 4
        WHEN '11-20' THEN 5
        WHEN 'Above 20' THEN 6
    END;


-- 4. Inspect the category hierarchy recursively
WITH RECURSIVE category_tree AS (
    SELECT
        category_id,
        category_name,
        parent_id,
        category_id AS root_id,
        category_name AS root_name,
        0 AS depth,
        ARRAY[category_id] AS category_path
    FROM categories
    WHERE parent_id IS NULL

    UNION ALL

    SELECT
        child.category_id,
        child.category_name,
        child.parent_id,
        parent.root_id,
        parent.root_name,
        parent.depth + 1,
        parent.category_path || child.category_id
    FROM categories AS child
    JOIN category_tree AS parent
        ON child.parent_id = parent.category_id
    WHERE NOT child.category_id = ANY(parent.category_path)
)
SELECT
    COUNT(*) AS reachable_categories,
    COUNT(DISTINCT root_id) AS root_categories,
    MAX(depth) AS maximum_depth
FROM category_tree;


-- 5. Check for categories not reachable from a root
WITH RECURSIVE category_tree AS (
    SELECT
        category_id,
        ARRAY[category_id] AS category_path
    FROM categories
    WHERE parent_id IS NULL

    UNION ALL

    SELECT
        child.category_id,
        parent.category_path || child.category_id
    FROM categories AS child
    JOIN category_tree AS parent
        ON child.parent_id = parent.category_id
    WHERE NOT child.category_id = ANY(parent.category_path)
)
SELECT
    c.category_id,
    c.category_name,
    c.parent_id
FROM categories AS c
WHERE NOT EXISTS (
    SELECT 1
    FROM category_tree AS ct
    WHERE ct.category_id = c.category_id
)
ORDER BY c.category_id;


-- 6. Inspect products with low or negative stock
SELECT
    p.product_id,
    p.product_name,
    p.stock_quantity,
    c.category_name,
    c.category_id
FROM products AS p
LEFT JOIN categories AS c
    ON c.category_id = p.category_id
WHERE p.stock_quantity <= 10
ORDER BY p.stock_quantity, p.product_name;


-- 7. Product counts and stock totals by assigned category
SELECT
    c.category_id,
    c.category_name,
    COUNT(p.product_id) AS product_count,
    COALESCE(SUM(p.stock_quantity), 0) AS total_stock,
    COUNT(p.product_id) FILTER (
        WHERE p.stock_quantity <= 5
    ) AS products_at_most_5
FROM categories AS c
LEFT JOIN products AS p
    ON p.category_id = c.category_id
GROUP BY c.category_id, c.category_name
ORDER BY c.category_id;


-- 8. Products without a category
SELECT
    COUNT(*) AS uncategorised_products
FROM products
WHERE category_id IS NULL;
