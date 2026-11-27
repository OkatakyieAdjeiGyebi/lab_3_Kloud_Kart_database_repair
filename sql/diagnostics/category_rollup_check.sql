-- 1. Stock distribution
SELECT
    CASE
        WHEN stock_quantity < 0 THEN 'Negative'
        WHEN stock_quantity = 0 THEN 'Zero'
        WHEN stock_quantity BETWEEN 1 AND 5 THEN '1-5'
        WHEN stock_quantity BETWEEN 6 AND 10 THEN '6-10'
        WHEN stock_quantity BETWEEN 11 AND 20 THEN '11-20'
        ELSE 'Above 20'
    END AS stock_band,
    COUNT(*) AS product_count
FROM products
GROUP BY 1
ORDER BY
    CASE
        WHEN MIN(stock_quantity) < 0 THEN 1
        WHEN MIN(stock_quantity) = 0 THEN 2
        WHEN MIN(stock_quantity) BETWEEN 1 AND 5 THEN 3
        WHEN MIN(stock_quantity) BETWEEN 6 AND 10 THEN 4
        WHEN MIN(stock_quantity) BETWEEN 11 AND 20 THEN 5
        ELSE 6
    END;


-- 2. Recursive category reachability
WITH RECURSIVE category_tree AS (
    SELECT
        category_id,
        parent_id,
        1 AS depth,
        ARRAY[category_id] AS path
    FROM categories
    WHERE parent_id IS NULL

    UNION ALL

    SELECT
        c.category_id,
        c.parent_id,
        ct.depth + 1,
        ct.path || c.category_id
    FROM categories c
    JOIN category_tree ct
        ON c.parent_id = ct.category_id
    WHERE NOT c.category_id = ANY(ct.path)
)
SELECT
    (SELECT COUNT(*) FROM categories) AS total_categories,
    COUNT(*) AS reachable_categories,
    COUNT(*) FILTER (WHERE depth = 1) AS root_categories,
    MAX(depth) AS maximum_depth
FROM category_tree;


-- 3. Categories not reachable from a root
WITH RECURSIVE category_tree AS (
    SELECT category_id, ARRAY[category_id] AS path
    FROM categories
    WHERE parent_id IS NULL

    UNION ALL

    SELECT
        c.category_id,
        ct.path || c.category_id
    FROM categories c
    JOIN category_tree ct
        ON c.parent_id = ct.category_id
    WHERE NOT c.category_id = ANY(ct.path)
)
SELECT c.category_id, c.category_name, c.parent_id
FROM categories c
WHERE NOT EXISTS (
    SELECT 1
    FROM category_tree ct
    WHERE ct.category_id = c.category_id
);


-- 4. Recursive stock rollup: every category includes its descendants
WITH RECURSIVE category_descendants AS (
    SELECT
        category_id AS ancestor_id,
        category_id AS descendant_id,
        ARRAY[category_id] AS path
    FROM categories

    UNION ALL

    SELECT
        cd.ancestor_id,
        c.category_id,
        cd.path || c.category_id
    FROM category_descendants cd
    JOIN categories c
        ON c.parent_id = cd.descendant_id
    WHERE NOT c.category_id = ANY(cd.path)
)
SELECT
    c.category_id,
    c.category_name,
    COUNT(p.product_id) AS products_in_subtree,
    COALESCE(SUM(p.stock_quantity), 0) AS total_stock_in_subtree,
    COUNT(p.product_id) FILTER (
        WHERE p.stock_quantity <= 5
    ) AS products_at_most_5,
    COUNT(p.product_id) FILTER (
        WHERE p.stock_quantity < 0
    ) AS products_with_negative_stock
FROM categories c
LEFT JOIN category_descendants cd
    ON cd.ancestor_id = c.category_id
LEFT JOIN products p
    ON p.category_id = cd.descendant_id
GROUP BY c.category_id, c.category_name
ORDER BY c.category_id;