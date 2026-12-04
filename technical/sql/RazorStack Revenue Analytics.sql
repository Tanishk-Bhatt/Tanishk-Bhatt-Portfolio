-- RazorStack Revenue Analytics
-- Synthetic / Illustrative Portfolio Dataset
-- PostgreSQL-compatible SQL
-- Load the Excel sheets into the matching tables below before running the analysis queries.
-- Monetary fields are synthetic USD amounts.

-- ============================================================
-- 0. SCHEMA
-- ============================================================

CREATE TABLE IF NOT EXISTS customers (
    customer_id VARCHAR(10) PRIMARY KEY,
    customer_name VARCHAR(150) NOT NULL,
    segment VARCHAR(30) NOT NULL,
    region VARCHAR(50) NOT NULL,
    country VARCHAR(80) NOT NULL,
    industry VARCHAR(80),
    employee_count INTEGER,
    customer_since DATE
);

CREATE TABLE IF NOT EXISTS products (
    product_id VARCHAR(10) PRIMARY KEY,
    product_name VARCHAR(100) NOT NULL,
    description TEXT,
    list_price_mrr NUMERIC(12,2)
);

CREATE TABLE IF NOT EXISTS sales_reps (
    sales_rep_id VARCHAR(10) PRIMARY KEY,
    rep_name VARCHAR(100) NOT NULL,
    region VARCHAR(50),
    role VARCHAR(50)
);

CREATE TABLE IF NOT EXISTS pipeline_stages (
    stage_id VARCHAR(10) PRIMARY KEY,
    stage_name VARCHAR(100) NOT NULL,
    stage_order INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS deals (
    deal_id VARCHAR(10) PRIMARY KEY,
    customer_id VARCHAR(10) NOT NULL REFERENCES customers(customer_id),
    sales_rep_id VARCHAR(10) NOT NULL REFERENCES sales_reps(sales_rep_id),
    product_id VARCHAR(10) NOT NULL REFERENCES products(product_id),
    deal_type VARCHAR(30) NOT NULL,
    stage_id VARCHAR(10) NOT NULL REFERENCES pipeline_stages(stage_id),
    created_date DATE NOT NULL,
    closed_date DATE,
    arr_value NUMERIC(14,2) NOT NULL,
    probability NUMERIC(5,2)
);

CREATE TABLE IF NOT EXISTS deal_stage_history (
    history_id VARCHAR(12) PRIMARY KEY,
    deal_id VARCHAR(10) NOT NULL REFERENCES deals(deal_id),
    stage_id VARCHAR(10) NOT NULL REFERENCES pipeline_stages(stage_id),
    stage_entered_date DATE NOT NULL
);

CREATE TABLE IF NOT EXISTS subscriptions (
    subscription_id VARCHAR(12) PRIMARY KEY,
    customer_id VARCHAR(10) NOT NULL REFERENCES customers(customer_id),
    product_id VARCHAR(10) NOT NULL REFERENCES products(product_id),
    source_deal_id VARCHAR(10) NOT NULL REFERENCES deals(deal_id),
    start_date DATE NOT NULL,
    end_date DATE,
    mrr NUMERIC(14,2) NOT NULL,
    status VARCHAR(20) NOT NULL,
    revenue_type VARCHAR(30) NOT NULL
);

CREATE TABLE IF NOT EXISTS calendar (
    month_start DATE PRIMARY KEY,
    month_end DATE NOT NULL,
    year INTEGER NOT NULL,
    quarter VARCHAR(2) NOT NULL,
    month_number INTEGER NOT NULL,
    month_name VARCHAR(20) NOT NULL
);

-- ============================================================
-- 1. REVENUE
-- ============================================================

-- BUSINESS QUESTION:
-- What is the monthly recurring revenue run-rate, ARR, and month-over-month growth?
WITH monthly_revenue AS (
    SELECT c.month_end, COALESCE(SUM(s.mrr), 0) AS mrr
    FROM calendar c
    LEFT JOIN subscriptions s
      ON s.start_date <= c.month_end
     AND (s.end_date IS NULL OR s.end_date > c.month_end)
    GROUP BY c.month_end
)
SELECT
    month_end,
    ROUND(mrr, 2) AS mrr,
    ROUND(mrr * 12, 2) AS arr,
    ROUND(100.0 * (mrr / NULLIF(LAG(mrr) OVER (ORDER BY month_end), 0) - 1), 2) AS mom_growth_pct
FROM monthly_revenue
ORDER BY month_end;

-- BUSINESS QUESTION:
-- Which customer segment generates the most year-end ARR?
WITH year_end_arr AS (
    SELECT c.segment, SUM(s.mrr) * 12 AS arr
    FROM subscriptions s
    INNER JOIN customers c ON c.customer_id = s.customer_id
    WHERE s.start_date <= DATE '2025-12-31'
      AND (s.end_date IS NULL OR s.end_date > DATE '2025-12-31')
    GROUP BY c.segment
)
SELECT
    segment,
    ROUND(arr, 2) AS arr,
    ROUND(100.0 * arr / SUM(arr) OVER (), 2) AS arr_share_pct
FROM year_end_arr
ORDER BY arr DESC;

-- BUSINESS QUESTION:
-- Which regions contribute the most year-end ARR?
SELECT
    c.region,
    ROUND(SUM(s.mrr) * 12, 2) AS arr
FROM subscriptions s
INNER JOIN customers c ON c.customer_id = s.customer_id
WHERE s.start_date <= DATE '2025-12-31'
  AND (s.end_date IS NULL OR s.end_date > DATE '2025-12-31')
GROUP BY c.region
ORDER BY arr DESC;

-- BUSINESS QUESTION:
-- What is the average contract value for deals closed won in 2025?
SELECT ROUND(AVG(arr_value), 2) AS average_contract_value
FROM deals
WHERE stage_id = 'S06'
  AND closed_date >= DATE '2025-01-01'
  AND closed_date < DATE '2026-01-01';

-- BUSINESS QUESTION:
-- Is recurring revenue growth accelerating or slowing over the year?
WITH monthly_revenue AS (
    SELECT c.month_end, COALESCE(SUM(s.mrr), 0) AS mrr
    FROM calendar c
    LEFT JOIN subscriptions s
      ON s.start_date <= c.month_end
     AND (s.end_date IS NULL OR s.end_date > c.month_end)
    GROUP BY c.month_end
),
growth AS (
    SELECT month_end, mrr,
           100.0 * (mrr / NULLIF(LAG(mrr) OVER (ORDER BY month_end), 0) - 1) AS mom_growth_pct
    FROM monthly_revenue
)
SELECT
    CASE
        WHEN EXTRACT(MONTH FROM month_end) BETWEEN 2 AND 6 THEN 'H1 growth'
        WHEN EXTRACT(MONTH FROM month_end) BETWEEN 7 AND 12 THEN 'H2 growth'
    END AS period,
    ROUND(AVG(mom_growth_pct), 2) AS average_mom_growth_pct
FROM growth
WHERE month_end <> DATE '2025-01-31'
GROUP BY 1
ORDER BY 1;

-- ============================================================
-- 2. SALES PIPELINE
-- ============================================================

-- BUSINESS QUESTION:
-- How many deals currently sit in each pipeline stage?
SELECT ps.stage_name, COUNT(d.deal_id) AS deal_count
FROM pipeline_stages ps
LEFT JOIN deals d ON d.stage_id = ps.stage_id
GROUP BY ps.stage_order, ps.stage_name
ORDER BY ps.stage_order;

-- BUSINESS QUESTION:
-- Where is the current open pipeline value concentrated?
SELECT
    ps.stage_name,
    COUNT(d.deal_id) AS open_deal_count,
    ROUND(COALESCE(SUM(d.arr_value), 0), 2) AS pipeline_arr
FROM pipeline_stages ps
LEFT JOIN deals d ON d.stage_id = ps.stage_id
WHERE ps.stage_id IN ('S01','S02','S03','S04','S05')
GROUP BY ps.stage_order, ps.stage_name
ORDER BY ps.stage_order;

-- BUSINESS QUESTION:
-- What is the closed win rate for deals closed during 2025?
SELECT
    ROUND(
        100.0 * SUM(CASE WHEN stage_id = 'S06' THEN 1 ELSE 0 END)
        / NULLIF(COUNT(*), 0), 2
    ) AS win_rate_pct
FROM deals
WHERE closed_date >= DATE '2025-01-01'
  AND closed_date < DATE '2026-01-01'
  AND stage_id IN ('S06','S07');

-- BUSINESS QUESTION:
-- At which funnel transitions are deals dropping out or not advancing?
WITH reached AS (
    SELECT d.deal_id, dsh.stage_id, ps.stage_order
    FROM deals d
    INNER JOIN deal_stage_history dsh ON dsh.deal_id = d.deal_id
    INNER JOIN pipeline_stages ps ON ps.stage_id = dsh.stage_id
    WHERE d.created_date >= DATE '2025-01-01'
      AND d.created_date < DATE '2026-01-01'
      AND dsh.stage_id IN ('S01','S02','S03','S04','S05','S06')
    GROUP BY d.deal_id, dsh.stage_id, ps.stage_order
),
stage_counts AS (
    SELECT stage_id, stage_order, COUNT(DISTINCT deal_id) AS reached_deals
    FROM reached
    GROUP BY stage_id, stage_order
),
transitions AS (
    SELECT
        a.stage_id AS from_stage_id, b.stage_id AS to_stage_id,
        a.reached_deals AS from_deals, b.reached_deals AS to_deals,
        a.reached_deals - b.reached_deals AS drop_count,
        100.0 * (a.reached_deals - b.reached_deals) / NULLIF(a.reached_deals, 0) AS leakage_pct
    FROM stage_counts a
    INNER JOIN stage_counts b ON b.stage_order = a.stage_order + 1
)
SELECT
    ps1.stage_name AS from_stage,
    ps2.stage_name AS to_stage,
    from_deals, to_deals, drop_count,
    ROUND(leakage_pct, 2) AS leakage_pct
FROM transitions t
INNER JOIN pipeline_stages ps1 ON ps1.stage_id = t.from_stage_id
INNER JOIN pipeline_stages ps2 ON ps2.stage_id = t.to_stage_id
ORDER BY drop_count DESC;

-- BUSINESS QUESTION:
-- How long does it take to close a deal?
SELECT ROUND(AVG(closed_date - created_date), 1) AS average_sales_cycle_days
FROM deals
WHERE closed_date >= DATE '2025-01-01'
  AND closed_date < DATE '2026-01-01';

-- BUSINESS QUESTION:
-- What is the average closed-won deal size?
SELECT ROUND(AVG(arr_value), 2) AS average_closed_won_deal_arr
FROM deals
WHERE stage_id = 'S06'
  AND closed_date >= DATE '2025-01-01'
  AND closed_date < DATE '2026-01-01';

-- BUSINESS QUESTION:
-- Which sales representatives have the strongest win rates and won ARR?
WITH rep_results AS (
    SELECT
        d.sales_rep_id,
        COUNT(*) AS closed_deals,
        SUM(CASE WHEN d.stage_id = 'S06' THEN 1 ELSE 0 END) AS won_deals,
        SUM(CASE WHEN d.stage_id = 'S06' THEN d.arr_value ELSE 0 END) AS won_arr
    FROM deals d
    WHERE d.closed_date >= DATE '2025-01-01'
      AND d.closed_date < DATE '2026-01-01'
      AND d.stage_id IN ('S06','S07')
    GROUP BY d.sales_rep_id
),
ranked AS (
    SELECT *,
        won_deals::NUMERIC / NULLIF(closed_deals, 0) AS win_rate,
        RANK() OVER (ORDER BY won_deals::NUMERIC / NULLIF(closed_deals, 0) DESC) AS win_rate_rank
    FROM rep_results
)
SELECT
    sr.rep_name, r.closed_deals, r.won_deals,
    ROUND(100.0 * r.win_rate, 2) AS win_rate_pct,
    ROUND(r.won_arr, 2) AS won_arr,
    r.win_rate_rank
FROM ranked r
INNER JOIN sales_reps sr ON sr.sales_rep_id = r.sales_rep_id
ORDER BY r.win_rate DESC, r.won_arr DESC;

-- ============================================================
-- 3. CUSTOMER ANALYTICS
-- ============================================================

-- BUSINESS QUESTION:
-- Which customers contribute the most year-end ARR?
WITH customer_arr AS (
    SELECT c.customer_id, c.customer_name, c.segment, SUM(s.mrr) * 12 AS arr
    FROM subscriptions s
    INNER JOIN customers c ON c.customer_id = s.customer_id
    WHERE s.start_date <= DATE '2025-12-31'
      AND (s.end_date IS NULL OR s.end_date > DATE '2025-12-31')
    GROUP BY c.customer_id, c.customer_name, c.segment
)
SELECT
    customer_name, segment, ROUND(arr, 2) AS arr,
    RANK() OVER (ORDER BY arr DESC) AS revenue_rank
FROM customer_arr
ORDER BY revenue_rank;

-- BUSINESS QUESTION:
-- How concentrated is year-end ARR among the top 10 customers?
WITH customer_arr AS (
    SELECT c.customer_id, SUM(s.mrr) * 12 AS arr
    FROM subscriptions s
    INNER JOIN customers c ON c.customer_id = s.customer_id
    WHERE s.start_date <= DATE '2025-12-31'
      AND (s.end_date IS NULL OR s.end_date > DATE '2025-12-31')
    GROUP BY c.customer_id
),
ranked AS (
    SELECT arr, ROW_NUMBER() OVER (ORDER BY arr DESC) AS rn
    FROM customer_arr
)
SELECT ROUND(100.0 * SUM(CASE WHEN rn <= 10 THEN arr ELSE 0 END) / SUM(arr), 2)
       AS top_10_arr_share_pct
FROM ranked;

-- BUSINESS QUESTION:
-- How much 2025 subscription ARR came from new versus existing customers?
SELECT
    CASE
        WHEN c.customer_since >= DATE '2025-01-01'
         AND c.customer_since < DATE '2026-01-01' THEN 'New customer'
        ELSE 'Existing customer'
    END AS customer_cohort,
    ROUND(SUM(s.mrr) * 12, 2) AS subscription_arr_started_in_2025
FROM subscriptions s
INNER JOIN customers c ON c.customer_id = s.customer_id
WHERE s.start_date >= DATE '2025-01-01'
  AND s.start_date < DATE '2026-01-01'
GROUP BY 1
ORDER BY subscription_arr_started_in_2025 DESC;

-- BUSINESS QUESTION:
-- Which customers churned during 2025, and what ARR was lost?
SELECT
    c.customer_name, c.segment,
    ROUND(SUM(s.mrr) * 12, 2) AS churned_arr,
    MAX(s.end_date) AS churn_date
FROM subscriptions s
INNER JOIN customers c ON c.customer_id = s.customer_id
WHERE s.end_date >= DATE '2025-01-01'
  AND s.end_date < DATE '2026-01-01'
GROUP BY c.customer_id, c.customer_name, c.segment
ORDER BY churned_arr DESC;

-- BUSINESS QUESTION:
-- How much expansion ARR was added during 2025?
SELECT ROUND(SUM(mrr) * 12, 2) AS expansion_arr
FROM subscriptions
WHERE revenue_type = 'Expansion'
  AND start_date >= DATE '2025-01-01'
  AND start_date < DATE '2026-01-01';

-- BUSINESS QUESTION:
-- What is net revenue retention for the 2024-12-31 customer base?
WITH beginning_mrr AS (
    SELECT COALESCE(SUM(mrr), 0) AS mrr
    FROM subscriptions
    WHERE start_date <= DATE '2024-12-31'
      AND (end_date IS NULL OR end_date > DATE '2024-12-31')
),
expansion_mrr AS (
    SELECT COALESCE(SUM(mrr), 0) AS mrr
    FROM subscriptions
    WHERE revenue_type = 'Expansion'
      AND start_date >= DATE '2025-01-01'
      AND start_date < DATE '2026-01-01'
),
churn_mrr AS (
    SELECT COALESCE(SUM(mrr), 0) AS mrr
    FROM subscriptions
    WHERE end_date >= DATE '2025-01-01'
      AND end_date < DATE '2026-01-01'
)
SELECT ROUND(100.0 * (b.mrr + e.mrr - ch.mrr) / NULLIF(b.mrr, 0), 2)
       AS net_revenue_retention_pct
FROM beginning_mrr b
CROSS JOIN expansion_mrr e
CROSS JOIN churn_mrr ch;

-- ============================================================
-- 4. PRODUCT ANALYTICS
-- ============================================================

-- BUSINESS QUESTION:
-- Which products generate the most year-end ARR?
SELECT
    p.product_name,
    ROUND(SUM(s.mrr) * 12, 2) AS arr
FROM subscriptions s
INNER JOIN products p ON p.product_id = s.product_id
WHERE s.start_date <= DATE '2025-12-31'
  AND (s.end_date IS NULL OR s.end_date > DATE '2025-12-31')
GROUP BY p.product_id, p.product_name
ORDER BY arr DESC;

-- BUSINESS QUESTION:
-- What is the year-end product mix?
WITH product_arr AS (
    SELECT p.product_id, p.product_name, SUM(s.mrr) * 12 AS arr
    FROM subscriptions s
    INNER JOIN products p ON p.product_id = s.product_id
    WHERE s.start_date <= DATE '2025-12-31'
      AND (s.end_date IS NULL OR s.end_date > DATE '2025-12-31')
    GROUP BY p.product_id, p.product_name
)
SELECT product_name, ROUND(arr, 2) AS arr,
       ROUND(100.0 * arr / SUM(arr) OVER (), 2) AS mix_pct
FROM product_arr
ORDER BY arr DESC;

-- BUSINESS QUESTION:
-- Which products have the widest customer adoption?
SELECT
    p.product_name,
    COUNT(DISTINCT s.customer_id) AS active_customers
FROM subscriptions s
INNER JOIN products p ON p.product_id = s.product_id
WHERE s.start_date <= DATE '2025-12-31'
  AND (s.end_date IS NULL OR s.end_date > DATE '2025-12-31')
GROUP BY p.product_id, p.product_name
ORDER BY active_customers DESC, p.product_name;

-- BUSINESS QUESTION:
-- Which products have the highest average closed-won deal value?
SELECT
    p.product_name,
    ROUND(AVG(d.arr_value), 2) AS average_won_deal_arr
FROM deals d
INNER JOIN products p ON p.product_id = d.product_id
WHERE d.stage_id = 'S06'
  AND d.closed_date >= DATE '2025-01-01'
  AND d.closed_date < DATE '2026-01-01'
GROUP BY p.product_id, p.product_name
ORDER BY average_won_deal_arr DESC;

-- ============================================================
-- 5. MANAGEMENT QUESTIONS
-- ============================================================

-- BUSINESS QUESTION:
-- Which customer segment should management prioritize for ARR scale?
WITH segment_arr AS (
    SELECT c.segment, SUM(s.mrr) * 12 AS arr
    FROM subscriptions s
    INNER JOIN customers c ON c.customer_id = s.customer_id
    WHERE s.start_date <= DATE '2025-12-31'
      AND (s.end_date IS NULL OR s.end_date > DATE '2025-12-31')
    GROUP BY c.segment
)
SELECT segment, ROUND(arr, 2) AS arr,
       RANK() OVER (ORDER BY arr DESC) AS arr_rank
FROM segment_arr
ORDER BY arr_rank;

-- BUSINESS QUESTION:
-- Which pipeline transition has the largest drop in reached deals?
WITH reached AS (
    SELECT d.deal_id, dsh.stage_id, ps.stage_order
    FROM deals d
    INNER JOIN deal_stage_history dsh ON dsh.deal_id = d.deal_id
    INNER JOIN pipeline_stages ps ON ps.stage_id = dsh.stage_id
    WHERE d.created_date >= DATE '2025-01-01'
      AND d.created_date < DATE '2026-01-01'
      AND dsh.stage_id IN ('S01','S02','S03','S04','S05','S06')
    GROUP BY d.deal_id, dsh.stage_id, ps.stage_order
),
stage_counts AS (
    SELECT stage_id, stage_order, COUNT(DISTINCT deal_id) AS reached_deals
    FROM reached
    GROUP BY stage_id, stage_order
),
drops AS (
    SELECT a.stage_id AS from_stage, b.stage_id AS to_stage,
           a.reached_deals - b.reached_deals AS drop_count
    FROM stage_counts a
    INNER JOIN stage_counts b ON b.stage_order = a.stage_order + 1
)
SELECT ps1.stage_name AS from_stage, ps2.stage_name AS to_stage, drop_count
FROM drops d
INNER JOIN pipeline_stages ps1 ON ps1.stage_id = d.from_stage
INNER JOIN pipeline_stages ps2 ON ps2.stage_id = d.to_stage
ORDER BY drop_count DESC
LIMIT 1;

-- BUSINESS QUESTION:
-- Which sales representatives have the highest win rates among reps with at least 10 closed deals?
WITH rep_results AS (
    SELECT sales_rep_id, COUNT(*) AS closed_deals,
           SUM(CASE WHEN stage_id = 'S06' THEN 1 ELSE 0 END) AS won_deals
    FROM deals
    WHERE closed_date >= DATE '2025-01-01'
      AND closed_date < DATE '2026-01-01'
      AND stage_id IN ('S06','S07')
    GROUP BY sales_rep_id
)
SELECT
    sr.rep_name, r.closed_deals, r.won_deals,
    ROUND(100.0 * r.won_deals / NULLIF(r.closed_deals, 0), 2) AS win_rate_pct
FROM rep_results r
INNER JOIN sales_reps sr ON sr.sales_rep_id = r.sales_rep_id
WHERE r.closed_deals >= 10
ORDER BY win_rate_pct DESC, r.won_deals DESC;

-- BUSINESS QUESTION:
-- Which 10 customers account for the largest share of year-end ARR?
WITH customer_arr AS (
    SELECT c.customer_id, c.customer_name, SUM(s.mrr) * 12 AS arr
    FROM subscriptions s
    INNER JOIN customers c ON c.customer_id = s.customer_id
    WHERE s.start_date <= DATE '2025-12-31'
      AND (s.end_date IS NULL OR s.end_date > DATE '2025-12-31')
    GROUP BY c.customer_id, c.customer_name
)
SELECT customer_name, ROUND(arr, 2) AS arr
FROM customer_arr
ORDER BY arr DESC
LIMIT 10;

-- BUSINESS QUESTION:
-- Which product should receive the strongest commercial focus based on ARR contribution?
WITH product_arr AS (
    SELECT p.product_name, SUM(s.mrr) * 12 AS arr
    FROM subscriptions s
    INNER JOIN products p ON p.product_id = s.product_id
    WHERE s.start_date <= DATE '2025-12-31'
      AND (s.end_date IS NULL OR s.end_date > DATE '2025-12-31')
    GROUP BY p.product_id, p.product_name
)
SELECT product_name, ROUND(arr, 2) AS arr
FROM product_arr
ORDER BY arr DESC
LIMIT 1;

-- BUSINESS QUESTION:
-- Which customer segment shows the strongest expansion potential relative to opening ARR?
WITH opening_arr AS (
    SELECT c.segment, SUM(s.mrr) * 12 AS opening_arr
    FROM subscriptions s
    INNER JOIN customers c ON c.customer_id = s.customer_id
    WHERE s.start_date <= DATE '2024-12-31'
      AND (s.end_date IS NULL OR s.end_date > DATE '2024-12-31')
    GROUP BY c.segment
),
expansion AS (
    SELECT c.segment, SUM(s.mrr) * 12 AS expansion_arr
    FROM subscriptions s
    INNER JOIN customers c ON c.customer_id = s.customer_id
    WHERE s.revenue_type = 'Expansion'
      AND s.start_date >= DATE '2025-01-01'
      AND s.start_date < DATE '2026-01-01'
    GROUP BY c.segment
)
SELECT
    o.segment,
    ROUND(o.opening_arr, 2) AS opening_arr,
    ROUND(COALESCE(e.expansion_arr, 0), 2) AS expansion_arr,
    ROUND(100.0 * COALESCE(e.expansion_arr, 0) / NULLIF(o.opening_arr, 0), 2) AS expansion_rate_pct
FROM opening_arr o
LEFT JOIN expansion e ON e.segment = o.segment
ORDER BY expansion_rate_pct DESC;
