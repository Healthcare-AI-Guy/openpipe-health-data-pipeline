-- Ambulatory Surgical Center Quality Measures - Facility (Care Compare):
-- one row per surgery center x NPI (101 centers report under two NPIs with separate case counts).
-- Two source rows with blank Facility ID are excluded.
-- facility_id is the 10-character ASC CCN (e.g. 05C0001831) and joins to facilities and surgery_centers.
-- ASC-1..ASC-4 are complication rates per 1,000 admissions; ASC-9/11/13/14 are percentages;
-- ASC-12/17/18 are 7-day risk-standardized hospital visit rates per 1,000 procedures;
-- ASC-19 is the risk-standardized hospital visit ratio after general surgery (1.0 = national expected).
SELECT
  trim("Facility ID") AS facility_id,
  CAST(trim("NPI") AS BIGINT) AS npi,
  TRY_CAST("Year" AS SMALLINT) AS year,
  CASE WHEN regexp_full_match(upper(trim("State")), '[A-Z]{2}') THEN upper(trim("State")) END AS state,
  TRY_CAST("ASC-1 Rate*" AS DOUBLE) AS asc1_burn_rate,
  TRY_CAST("ASC-2 Rate*" AS DOUBLE) AS asc2_fall_rate,
  TRY_CAST("ASC-3 Rate*" AS DOUBLE) AS asc3_wrong_site_rate,
  TRY_CAST("ASC-4 Rate*" AS DOUBLE) AS asc4_hospital_transfer_rate,
  TRY_CAST("ASC-9 Rate*" AS DOUBLE) AS asc9_colonoscopy_followup_pct,
  TRY_CAST("ASC-11 Rate*" AS DOUBLE) AS asc11_cataract_visual_pct,
  TRY_CAST("ASC-13 Rate*" AS DOUBLE) AS asc13_normothermia_pct,
  TRY_CAST("ASC-14 Rate*" AS DOUBLE) AS asc14_vitrectomy_pct,
  TRY_CAST("ASC-12 Total Cases" AS INTEGER) AS asc12_colonoscopy_cases,
  CASE
    WHEN "ASC-12 Performance Category" ILIKE 'better%' THEN 'better'
    WHEN "ASC-12 Performance Category" ILIKE 'worse%' THEN 'worse'
    WHEN "ASC-12 Performance Category" ILIKE 'no different%' THEN 'no different'
    WHEN "ASC-12 Performance Category" ILIKE '%too small%' THEN 'too small'
  END AS asc12_colonoscopy_category,
  TRY_CAST("ASC-12 RSHV Rate" AS DOUBLE) AS asc12_colonoscopy_visit_rate,
  TRY_CAST("ASC-17 Total Cases" AS INTEGER) AS asc17_orthopedic_cases,
  CASE
    WHEN "ASC-17 Performance Category" ILIKE 'better%' THEN 'better'
    WHEN "ASC-17 Performance Category" ILIKE 'worse%' THEN 'worse'
    WHEN "ASC-17 Performance Category" ILIKE 'no different%' THEN 'no different'
    WHEN "ASC-17 Performance Category" ILIKE '%too small%' THEN 'too small'
  END AS asc17_orthopedic_category,
  TRY_CAST("ASC-17 RSHV Rate" AS DOUBLE) AS asc17_orthopedic_visit_rate,
  TRY_CAST("ASC-18 Total Cases" AS INTEGER) AS asc18_urology_cases,
  CASE
    WHEN "ASC-18 Performance Category" ILIKE 'better%' THEN 'better'
    WHEN "ASC-18 Performance Category" ILIKE 'worse%' THEN 'worse'
    WHEN "ASC-18 Performance Category" ILIKE 'no different%' THEN 'no different'
    WHEN "ASC-18 Performance Category" ILIKE '%too small%' THEN 'too small'
  END AS asc18_urology_category,
  TRY_CAST("ASC-18 RSHV Rate" AS DOUBLE) AS asc18_urology_visit_rate,
  TRY_CAST("ASC-19 Total Cases" AS INTEGER) AS asc19_general_surgery_cases,
  CASE
    WHEN "ASC-19 Performance Category" ILIKE 'better%' THEN 'better'
    WHEN "ASC-19 Performance Category" ILIKE 'worse%' THEN 'worse'
    WHEN "ASC-19 Performance Category" ILIKE 'no different%' THEN 'no different'
    WHEN "ASC-19 Performance Category" ILIKE '%too small%' THEN 'too small'
  END AS asc19_general_surgery_category,
  TRY_CAST("ASC-19 RSHV Ratio" AS DOUBLE) AS asc19_general_surgery_visit_ratio
FROM read_csv('{{raw}}/fac/asc_facility.csv', header = true, all_varchar = true, nullstr = 'N/A')
WHERE nullif(trim("Facility ID"), '') IS NOT NULL
  AND regexp_full_match(trim("NPI"), '\d{10}')
