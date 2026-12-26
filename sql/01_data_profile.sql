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

-- 1.4 In which months did complaints change the most vs the previous month?
-- Top 10 by absolute % change, sign kept.
-- Note: early years have a small base, so their % changes look bigger.
WITH complaints_by_month AS (
  -- Step 1: complaints per month
  SELECT
    DATE_TRUNC(date_received, MONTH) AS month,
    COUNT(*) AS complaints
  FROM `bigquery-public-data.cfpb_complaints.complaint_database`
  GROUP BY month
),
with_prev AS (
  -- Step 2: add the previous month
  SELECT
    month,
    complaints,
    LAG(complaints) OVER (ORDER BY month) AS prev_complaints
  FROM complaints_by_month
)
SELECT
  month,
  complaints,
  prev_complaints,
  ROUND((complaints - prev_complaints) * 100 / prev_complaints, 1) AS change_pct
FROM with_prev
WHERE prev_complaints IS NOT NULL
ORDER BY ABS(change_pct) DESC
LIMIT 10;


-- 1.5 When did each product appear and disappear, and what share does it have?
-- Control: 18 rows, sum of complaints = 3,458,906, shares ~100% (100.1 due to rounding)
-- Finding: in April 2017 CFPB regrouped the product list. Old names stop,
--          new names start. A product_group mapping is needed.
WITH products AS (
  -- Step 1: one row per product
  SELECT
    product,
    MIN(date_received) AS first_received,
    MAX(date_received) AS last_received,
    COUNT(*) AS complaints
  FROM `bigquery-public-data.cfpb_complaints.complaint_database`
  GROUP BY product
)
SELECT
  product,
  complaints,
  first_received,
  last_received,
  SUM(complaints) OVER () AS total_complaints,
  ROUND(complaints * 100 / SUM(complaints) OVER (), 1) AS share_pct
FROM products
ORDER BY first_received, product;


-- 1.6 How did the product mix change from year to year?
-- Control: 125 rows, year totals match query 1.2, sum = 3,458,906
-- Finding: complaints grew 2.9x in 2019-2022 and credit reporting gave 89% of the growth.
--          All other products grew 41.4% (138,747 -> 196,192).
WITH product_year AS (
  -- Step 1: complaints per product and year
  SELECT
    product,
    EXTRACT(YEAR FROM date_received) AS year,
    COUNT(*) AS complaints
  FROM `bigquery-public-data.cfpb_complaints.complaint_database`
  GROUP BY product, year
),
with_totals AS (
  -- Step 2: add the year total
  SELECT
    product,
    year,
    complaints,
    SUM(complaints) OVER (PARTITION BY year) AS year_total
  FROM product_year
)
SELECT
  year,
  product,
  complaints,
  year_total,
  ROUND(complaints * 100 / year_total, 1) AS share_pct
FROM with_totals
ORDER BY year, complaints DESC;


-- 1.7 Which companies receive the credit reporting complaints (2022)?
-- Control: total = 604,224
-- Finding: 3 credit bureaus = 89.8% (542,789 complaints),
--          6 banks in the top 10 = 2.4% (14,413)
WITH company_complaints AS (
  -- Step 1: complaints per company
  SELECT
    company_name,
    COUNT(*) AS complaints
  FROM `bigquery-public-data.cfpb_complaints.complaint_database`
  WHERE EXTRACT(YEAR FROM date_received) = 2022
    AND product = 'Credit reporting, credit repair services, or other personal consumer reports'
  GROUP BY company_name
)
SELECT
  company_name,
  complaints,
  ROUND(complaints * 100 / SUM(complaints) OVER (), 1) AS share_pct
FROM company_complaints
ORDER BY complaints DESC
LIMIT 10;

-- 1.8 Which fields can we trust in each year? Share of empty values, %
-- Control: 13 rows, sum of complaints = 3,458,906
-- Finding: state, company_response_to_consumer, timely_response: reliable for all years.
--          consumer_disputed: use only 2012-2016 (70.2% empty in 2017, 100% from 2018).
--          company_public_response: not used, the answer is optional.
SELECT
  EXTRACT(YEAR FROM date_received) AS year,
  COUNT(*) AS complaints,
  ROUND(COUNTIF(state IS NULL) * 100 / COUNT(*), 1) AS null_state_pct,
  ROUND(COUNTIF(company_response_to_consumer IS NULL) * 100 / COUNT(*), 1) AS null_company_response_pct,
  ROUND(COUNTIF(timely_response IS NULL) * 100 / COUNT(*), 1) AS null_timely_pct,
  ROUND(COUNTIF(consumer_disputed IS NULL) * 100 / COUNT(*), 1) AS null_disputed_pct,
  ROUND(COUNTIF(company_public_response IS NULL) * 100 / COUNT(*), 1) AS null_public_response_pct
FROM `bigquery-public-data.cfpb_complaints.complaint_database`
GROUP BY year
ORDER BY year;

-- 1.9 When did consumer_disputed disappear in 2017?
-- Control: 12 rows, sum of complaints = 242,890
-- Finding: a sudden stop, not a gradual loss: 0% empty in Jan-Mar, 27.3% in April,
--          100% from May. It coincides with the product list change of 21-24 April (1.5).
--          Use this field only up to March 2017.
SELECT
  DATE_TRUNC(date_received, MONTH) as month,
  COUNT(*) AS complaints,
  ROUND(COUNTIF(consumer_disputed IS NULL) * 100 / COUNT(*),1) as null_disputed_pct
FROM `bigquery-public-data.cfpb_complaints.complaint_database`
WHERE EXTRACT(YEAR FROM date_received) = 2017
GROUP BY month
ORDER BY month

-- 1.10 What response types do companies give, and were they used all the time?
-- Control: sum of complaints = 3,458,906, shares = 100%
-- Finding: 75.5% closed with explanation, 20.2% with any relief, only 3.7% with money.
--          3 old types stopped: "with relief" / "without relief" in 2012, "Closed" in April 2017.
--          "In progress" (3.0%) is not an answer yet.
SELECT
  company_response_to_consumer,
  COUNT(*) AS complaints,
  ROUND((COUNT(*)/SUM(COUNT(*)) OVER()) * 100 ,1) AS share_pct,
  MIN(date_received) AS first_received,
  MAX(date_received) AS last_received
FROM `bigquery-public-data.cfpb_complaints.complaint_database`
GROUP BY company_response_to_consumer
ORDER BY share_pct DESC

-- 1.11 How many companies are there, and are big banks recorded under several names?
-- Finding: 6,694 companies. Each of the 4 big banks has exactly one name,
--          so company_name can be used for grouping without cleaning.
--          Checked for these 4 banks only.

-- 1.11a Number of companies
SELECT COUNT(DISTINCT company_name) AS companies
FROM `bigquery-public-data.cfpb_complaints.complaint_database`;

-- 1.11b Name variants of the 4 big banks
SELECT
  company_name,
  COUNT(*) AS complaints
FROM `bigquery-public-data.cfpb_complaints.complaint_database`
WHERE UPPER(company_name) LIKE '%BANK OF AMERICA%'
  OR UPPER(company_name) LIKE '%WELLS FARGO%'
  OR UPPER(company_name) LIKE '%JPMORGAN%'
  OR UPPER(company_name) LIKE '%CITIBANK%'
GROUP BY company_name
ORDER BY complaints DESC;

-- 1.12 Are all values in "state" real states, and how much do we lose on a map?
-- Control: total = 3,458,906; 63 distinct values = 51 states (incl. DC) + 12 other codes
-- Finding: 11,658 complaints (0.3%) have other codes, 41,114 (1.2%) have no state.
--          A map of 51 states covers 98.5% of complaints.
SELECT
  COUNT(*) AS complaints,
  COUNTIF(state NOT IN ('AL','AK','AZ','AR','CA','CO','CT','DE','DC','FL','GA','HI','ID',
    'IL','IN','IA','KS','KY','LA','ME','MD','MA','MI','MN','MS','MO',
    'MT','NE','NV','NH','NJ','NM','NY','NC','ND','OH','OK','OR','PA',
    'RI','SC','SD','TN','TX','UT','VT','VA','WA','WV','WI','WY')) AS other_codes,
  COUNTIF(state IS NULL) AS empty_state
FROM `bigquery-public-data.cfpb_complaints.complaint_database`;
