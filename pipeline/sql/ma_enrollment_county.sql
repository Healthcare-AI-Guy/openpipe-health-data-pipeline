-- CMS Monthly Enrollment by Contract/Plan/State/County (CPSC), enrollment file: enrollees per plan per county of
-- residence. "*" (10 or fewer enrollees) becomes NULL: hidden, not zero.
-- About 10,000 rows carry an SSA county code CMS did not map to a FIPS code or a state. Their state is filled from
-- the SSA state prefix (first two digits) when every mapped county with that prefix is in one state; county_fips stays NULL.
WITH raw AS (
  SELECT
    "Contract Number" AS contract_id,
    "Plan ID" AS plan_id,
    "SSA State County Code" AS ssa_code,
    nullif(trim("FIPS State County Code"), '') AS county_fips,
    nullif(trim("State"), '') AS state,
    nullif(trim("County"), '') AS county,
    CAST(TRY_CAST(nullif("Enrollment", '*') AS BIGINT) AS INTEGER) AS enrollment
  FROM read_csv('{{raw}}/ma_cpsc/enrollment.csv', header = true, all_varchar = true, encoding = 'windows-1252')
),
prefix AS (
  SELECT left(ssa_code, 2) AS p, min(state) AS state FROM raw WHERE state IS NOT NULL GROUP BY 1 HAVING count(DISTINCT state) = 1
)
SELECT raw.contract_id, raw.plan_id, raw.ssa_code, raw.county_fips, coalesce(raw.state, prefix.state) AS state, raw.county, raw.enrollment
FROM raw
LEFT JOIN prefix ON raw.state IS NULL AND prefix.p = left(raw.ssa_code, 2)
