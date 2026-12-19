-- Medicare Monthly Enrollment (CMS), county level: people with Medicare per county of residence, split into
-- Original Medicare (fee-for-service) and Medicare Advantage & other health plans.
-- Same picking rule as medicare_enrollment_state: the yearly figure for each complete year, and the latest month
-- for the newest year. "*" (fewer than 11 people) becomes NULL. Each state also has an 'Unknown' county row (FIPS ends 999).
WITH src AS (
  SELECT *, CAST("YEAR" AS SMALLINT) AS yr,
    CASE WHEN "MONTH" = 'Year' THEN NULL ELSE CAST(month(strptime("MONTH", '%B')) AS SMALLINT) END AS mon
  FROM read_csv('{{raw}}/medicare_enrollment.csv', header = true, all_varchar = true)
  WHERE "BENE_GEO_LVL" = 'County' AND "BENE_STATE_ABRVTN" NOT IN ('FO', 'UK') AND length(trim("BENE_FIPS_CD")) = 5
),
pick AS (
  SELECT *, bool_or(mon IS NULL) OVER (PARTITION BY trim("BENE_FIPS_CD"), yr) AS has_annual,
    max(mon) OVER (PARTITION BY trim("BENE_FIPS_CD"), yr) AS last_mon
  FROM src
)
SELECT
  trim("BENE_FIPS_CD") AS county_fips,
  "BENE_STATE_ABRVTN" AS state,
  trim("BENE_COUNTY_DESC") AS county,
  yr AS year,
  mon AS month,
  CAST(TRY_CAST("TOT_BENES" AS DOUBLE) AS BIGINT) AS total_benes,
  CAST(TRY_CAST("ORGNL_MDCR_BENES" AS DOUBLE) AS BIGINT) AS original_medicare_benes,
  CAST(TRY_CAST("MA_AND_OTH_BENES" AS DOUBLE) AS BIGINT) AS ma_other_benes,
  round(TRY_CAST("MA_AND_OTH_BENES" AS DOUBLE) / nullif(TRY_CAST("TOT_BENES" AS DOUBLE), 0), 4) AS ma_share,
  CAST(TRY_CAST("DUAL_TOT_BENES" AS DOUBLE) AS BIGINT) AS dual_benes,
  CAST(TRY_CAST("PRSCRPTN_DRUG_TOT_BENES" AS DOUBLE) AS BIGINT) AS part_d_benes
FROM pick
WHERE (has_annual AND mon IS NULL) OR (NOT has_annual AND mon = last_mon)
