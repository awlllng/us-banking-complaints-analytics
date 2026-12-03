-- Data profile: bigquery-public-data.cfpb_complaints.complaint_database
-- Source: CFPB Consumer Complaint Database (copy in BigQuery public datasets)
-- Control number: total rows = 3,458,906
-- Note: the copy covers 2011-12-01 to 2023-03-23.
--       2011 = December only, 2023 = incomplete (until 23 March).

-- 1.1 Integrity checks
-- Expected: total_rows = unique_ids = 3,458,906; null_ids = 0;
--           first_date = 2011-12-01; last_date = 2023-03-23; sent_before_received = 0
SELECT
  COUNT(*) AS total_rows,
  COUNT(DISTINCT complaint_id) AS unique_ids,
  COUNTIF(complaint_id IS NULL) AS null_ids,
  MIN(date_received) AS first_date,
  MAX(date_received) AS last_date,
  COUNTIF(date_sent_to_company < date_received) AS sent_before_received
FROM `bigquery-public-data.cfpb_complaints.complaint_database`;

-- 1.2 Complaints by year
-- Check: sum of complaints = 3,458,906; sum of shares is about 100%
SELECT
  year,
  complaints,
  total_complaints,
  ROUND(complaints * 100 / total_complaints, 1) AS share_pct
FROM (
  SELECT
    EXTRACT(YEAR FROM date_received) AS year,
    COUNT(*) AS complaints,
    SUM(COUNT(*)) OVER () AS total_complaints
  FROM `bigquery-public-data.cfpb_complaints.complaint_database`
  GROUP BY year
)
ORDER BY year;

-- 1.3 Complaints by month (2011, 2012, 2022, 2023) and share of the year
-- Check: year totals = 2,536 / 72,372 / 800,416 / 244,675
SELECT
  month,
  complaints,
  SUM(complaints) OVER (PARTITION BY EXTRACT(YEAR FROM month)) AS year_total,
  ROUND(
    complaints * 100 / SUM(complaints) OVER (PARTITION BY EXTRACT(YEAR FROM month)),
    1
  ) AS share_of_year_pct
FROM (
  SELECT
    DATE_TRUNC(date_received, MONTH) AS month,
    COUNT(*) AS complaints
  FROM `bigquery-public-data.cfpb_complaints.complaint_database`
  WHERE EXTRACT(YEAR FROM date_received) IN (2011, 2012, 2022, 2023)
  GROUP BY month
)
ORDER BY month;

-- 1.4 Biggest month-over-month changes in complaints (top 10 by absolute % change)
-- Change % = (current - previous) * 100 / previous; sign is kept (+ growth, - drop).
-- Check: 136 months in total, sum of complaints = 3,458,906 (135 rows after the first
--        month is dropped); March 2012 is in the top: 3,509 -> 6,230 (+77.5%).
-- Notes: March 2023 is incomplete (data until 23 March), so its drop is not real.
--        Early months have a small base, so percentages are inflated; an optional
--        minimum base can be added with: AND prev_complaints >= <threshold>
SELECT
  month,
  complaints,
  prev_complaints,
  ROUND((complaints - prev_complaints) * 100 / prev_complaints, 1) AS change_pct
FROM (
  SELECT
    month,
    complaints,
    LAG(complaints) OVER (ORDER BY month) AS prev_complaints
  FROM (
    SELECT
      DATE_TRUNC(date_received, MONTH) AS month,
      COUNT(*) AS complaints
    FROM `bigquery-public-data.cfpb_complaints.complaint_database`
    GROUP BY month
  )
)
WHERE prev_complaints IS NOT NULL
ORDER BY ABS(change_pct) DESC
LIMIT 10;

-- 1.5 Products: first and last complaint date, complaints, share
-- Control: 18 rows, sum of complaints = 3,458,906, sum of share_pct ~ 100 (100.1 due to rounding)
-- Finding: in April 2017 CFPB regrouped the product list (old names stop on 2017-04-21/22,
--          new names start on 2017-04-21/24). Only Mortgage, Student loan and
--          Debt collection run continuously. A product_group mapping is needed.
SELECT
  product,
  complaints,
  first_received,
  last_received,
  SUM(complaints) OVER () AS total_complaints,
  ROUND((complaints / SUM(complaints) OVER ()) * 100, 1) AS share_pct
FROM (
  SELECT
    product,
    MIN(date_received) AS first_received,
    MAX(date_received) AS last_received,
    COUNT(*) AS complaints
  FROM `bigquery-public-data.cfpb_complaints.complaint_database`
  GROUP BY product
)
ORDER BY first_received;
