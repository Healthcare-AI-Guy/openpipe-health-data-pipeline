-- Dashboard rollup: Medicare Part D volume per drug × state.
-- Two sets of figures, on purpose:
--   prescribers / claims / fills_30day / drug_cost   summed from the partd_drug Parquet, so they equal what a scan of that table gives.
--     CMS leaves out any prescriber with 10 or fewer claims of a drug, so these undercount the state.
--   total_*   CMS's own state totals from "Medicare Part D Prescribers - by Geography and Drug", which count every prescriber.
-- States come from the union of both, so a drug sold only through low-volume prescribers still has its state total.
WITH detail AS (
  SELECT brand_name, generic_name, state, year,
    CAST(count(DISTINCT npi) AS INTEGER) AS prescribers,
    CAST(sum(tot_claims) AS BIGINT) AS claims,
    sum(tot_30day_fills) AS fills_30day,
    sum(tot_drug_cost) AS drug_cost
  FROM read_parquet('{{parquet}}/partd_drug.parquet')
  WHERE state IS NOT NULL
  GROUP BY 1, 2, 3, 4
),
fips AS (
  SELECT DISTINCT trim("BENE_FIPS_CD") AS fips, "BENE_STATE_ABRVTN" AS state
  FROM read_csv('{{raw}}/medicare_enrollment.csv', header = true, all_varchar = true)
  WHERE "BENE_GEO_LVL" = 'State' AND length(trim("BENE_FIPS_CD")) = 2
),
geo AS (
  SELECT trim(g."Brnd_Name") AS brand_name, trim(g."Gnrc_Name") AS generic_name, fips.state, CAST({{year}} AS SMALLINT) AS year,
    CAST(sum(TRY_CAST(g."Tot_Prscrbrs" AS INTEGER)) AS INTEGER) AS total_prescribers,
    CAST(sum(TRY_CAST(g."Tot_Clms" AS BIGINT)) AS BIGINT) AS total_claims,
    sum(TRY_CAST(g."Tot_Drug_Cst" AS DOUBLE)) AS total_drug_cost,
    CAST(sum(TRY_CAST(g."Tot_Benes" AS INTEGER)) AS INTEGER) AS total_benes
  FROM read_csv('{{raw}}/partd_geo.csv', header = true, all_varchar = true) g
  JOIN fips ON fips.fips = lpad(g."Prscrbr_Geo_Cd", 2, '0')
  WHERE g."Prscrbr_Geo_Lvl" = 'State'
  GROUP BY 1, 2, 3, 4
)
SELECT
  coalesce(d.brand_name, g.brand_name) AS brand_name,
  coalesce(d.generic_name, g.generic_name) AS generic_name,
  coalesce(d.state, g.state) AS state,
  coalesce(d.year, g.year) AS year,
  d.prescribers, d.claims, d.fills_30day, d.drug_cost,
  g.total_prescribers, g.total_claims, g.total_drug_cost, g.total_benes
FROM detail d
FULL JOIN geo g ON g.brand_name = d.brand_name AND g.generic_name = d.generic_name AND g.state = d.state AND g.year = d.year
