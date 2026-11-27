-- KLOUDKART: FINAL MONDAY CUSTOMER SPENDING REPORT
-- Run from PowerShell using the command provided below.
-- The report results are written inside the container to /tmp/monday_report_output.txt.
-- After execution, use docker cp to copy that output file to your project folder.

\timing on
\pset pager off
\o /tmp/monday_report_output.txt

\echo 'KLOUDKART MONDAY REPORT'
\echo 'Generated at:'
SELECT CURRENT_TIMESTAMP AS report_generated_at;

-- Supporting index for the report queries.
CREATE INDEX IF NOT EXISTS orders_reporting_customer_date_idx
ON orders (customer_id, order_date)
INCLUDE (total_amount)
WHERE customer_id IS NOT NULL
  AND LOWER(BTRIM(status)) IN ('completed', 'complete', 'shipped');

ANALYZE orders;

\echo ''
\echo '============================================================'
\echo '1. CUSTOMER SUMMARY: LIFETIME SPEND, 12 MONTHS, TOP 100'
\echo '============================================================'

WITH
report_window AS (
    SELECT DATE_TRUNC('month', CURRENT_DATE)::date AS current_month
),
eligible_orders AS (
    SELECT
        o.order_id,
        o.customer_id,
        o.order_date,
        o.total_amount
    FROM orders AS o
    WHERE LOWER(BTRIM(o.status)) IN ('completed', 'complete', 'shipped')
      AND o.order_date <= CURRENT_TIMESTAMP
      AND o.customer_id IS NOT NULL
),
lifetime_spending AS (
    SELECT
        customer_id,
        SUM(total_amount) AS total_spent,
        COUNT(*) AS order_count
    FROM eligible_orders
    GROUP BY customer_id
),
monthly_spending AS (
    SELECT
        eo.customer_id,
        DATE_TRUNC('month', eo.order_date)::date AS month_start,
        SUM(eo.total_amount) AS monthly_total
    FROM eligible_orders AS eo
    CROSS JOIN report_window AS rw
    WHERE eo.order_date >= rw.current_month - INTERVAL '11 months'
    GROUP BY
        eo.customer_id,
        DATE_TRUNC('month', eo.order_date)::date
),
customer_month_grid AS (
    SELECT
        c.customer_id,
        (rw.current_month - (gs.month_offset * INTERVAL '1 month'))::date AS month_start
    FROM customers AS c
    CROSS JOIN report_window AS rw
    CROSS JOIN GENERATE_SERIES(0, 11) AS gs(month_offset)
),
monthly_spending_summary AS (
    SELECT
        cmg.customer_id,
        JSONB_OBJECT_AGG(
            TO_CHAR(cmg.month_start, 'YYYY-MM'),
            COALESCE(ms.monthly_total, 0)
            ORDER BY cmg.month_start
        ) AS monthly_spend
    FROM customer_month_grid AS cmg
    LEFT JOIN monthly_spending AS ms
      ON ms.customer_id = cmg.customer_id
     AND ms.month_start = cmg.month_start
    GROUP BY cmg.customer_id
),
customer_summary AS (
    SELECT
        c.customer_id,
        c.full_name,
        c.email,
        COALESCE(ls.total_spent, 0)::numeric(18,2) AS total_spent,
        COALESCE(ls.order_count, 0)::bigint AS order_count,
        mss.monthly_spend
    FROM customers AS c
    LEFT JOIN lifetime_spending AS ls
      ON ls.customer_id = c.customer_id
    LEFT JOIN monthly_spending_summary AS mss
      ON mss.customer_id = c.customer_id
),
ranked_customers AS (
    SELECT
        cs.*,
        ROW_NUMBER() OVER (
            ORDER BY cs.total_spent DESC, cs.customer_id ASC
        ) AS customer_rank
    FROM customer_summary AS cs
)
SELECT
    customer_id,
    full_name,
    email,
    total_spent,
    order_count,
    monthly_spend,
    customer_rank,
    (customer_rank <= 100) AS is_top_100
FROM ranked_customers
ORDER BY customer_rank;

\echo ''
\echo '============================================================'
\echo '2. WEEKLY SPENDING AND RUNNING TOTAL PER CUSTOMER'
\echo '============================================================'

WITH
eligible_orders AS (
    SELECT
        o.customer_id,
        o.order_date,
        o.total_amount
    FROM orders AS o
    WHERE LOWER(BTRIM(o.status)) IN ('completed', 'complete', 'shipped')
      AND o.order_date <= CURRENT_TIMESTAMP
      AND o.customer_id IS NOT NULL
),
weekly_spending AS (
    SELECT
        customer_id,
        DATE_TRUNC('week', order_date)::date AS week_start,
        COUNT(*) AS weekly_order_count,
        SUM(total_amount) AS weekly_spend
    FROM eligible_orders
    GROUP BY
        customer_id,
        DATE_TRUNC('week', order_date)::date
),
weekly_running_totals AS (
    SELECT
        customer_id,
        week_start,
        (week_start + INTERVAL '6 days')::date AS week_end,
        weekly_order_count,
        weekly_spend,
        SUM(weekly_spend) OVER (
            PARTITION BY customer_id
            ORDER BY week_start
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS running_total
    FROM weekly_spending
)
SELECT
    w.customer_id,
    c.full_name,
    w.week_start,
    w.week_end,
    w.weekly_order_count,
    w.weekly_spend,
    w.running_total
FROM weekly_running_totals AS w
JOIN customers AS c
  ON c.customer_id = w.customer_id
ORDER BY
    w.customer_id,
    w.week_start;

\echo ''
\echo 'END OF REPORT'
\o
