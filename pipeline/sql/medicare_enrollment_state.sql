-- Medicare Monthly Enrollment (CMS): people with Medicare per state, split into Original Medicare
-- (fee-for-service) and Medicare Advantage & other health plans. This is the denominator for every
-- fee-for-service figure elsewhere: it says how much of a state's Medicare population those tables can see.
-- One row per state and year: CMS's yearly figure for each complete year, and for the newest (incomplete) year
-- the latest month published (month is then set). The national row and the 'foreign' (FO) and 'unknown' (UK)
-- pseudo-states are left out, so summing states gives slightly less than the national total.
WITH src AS (
  SELECT *, CAST("YEAR" AS SMALLINT) AS yr,
    CASE WHEN "MONTH" = 'Year' THEN NULL ELSE CAST(month(strptime("MONTH", '%B')) AS SMALLINT) END AS mon
  FROM read_csv('{{raw}}/medicare_enrollment.csv', header = true, all_varchar = true)
  WHERE "BENE_GEO_LVL" = 'State' AND "BENE_STATE_ABRVTN" NOT IN ('FO', 'UK')
),
pick AS (
  SELECT *, bool_or(mon IS NULL) OVER (PARTITION BY "BENE_STATE_ABRVTN", yr) AS has_annual,
    max(mon) OVER (PARTITION BY "BENE_STATE_ABRVTN", yr) AS last_mon
  FROM src
)
SELECT
  "BENE_STATE_ABRVTN" AS state,
  yr AS year,
  mon AS month,
  CAST(TRY_CAST("TOT_BENES" AS DOUBLE) AS BIGINT) AS total_benes,
  CAST(TRY_CAST("ORGNL_MDCR_BENES" AS DOUBLE) AS BIGINT) AS original_medicare_benes,
  CAST(TRY_CAST("MA_AND_OTH_BENES" AS DOUBLE) AS BIGINT) AS ma_other_benes,
  round(TRY_CAST("MA_AND_OTH_BENES" AS DOUBLE) / nullif(TRY_CAST("TOT_BENES" AS DOUBLE), 0), 4) AS ma_share,
  CAST(TRY_CAST("AGED_TOT_BENES" AS DOUBLE) AS BIGINT) AS aged_benes,
  CAST(TRY_CAST("DSBLD_TOT_BENES" AS DOUBLE) AS BIGINT) AS disabled_benes,
  CAST(TRY_CAST("DUAL_TOT_BENES" AS DOUBLE) AS BIGINT) AS dual_benes,
  CAST(TRY_CAST("PRSCRPTN_DRUG_TOT_BENES" AS DOUBLE) AS BIGINT) AS part_d_benes,
  CAST(TRY_CAST("PRSCRPTN_DRUG_PDP_BENES" AS DOUBLE) AS BIGINT) AS pdp_benes,
  CAST(TRY_CAST("PRSCRPTN_DRUG_MAPD_BENES" AS DOUBLE) AS BIGINT) AS mapd_benes
FROM pick
WHERE (has_annual AND mon IS NULL) OR (NOT has_annual AND mon = last_mon)
