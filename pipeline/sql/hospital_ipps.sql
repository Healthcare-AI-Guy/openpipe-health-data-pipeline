-- IPPS Impact File, FY 2027 final rule as corrected (September 2026 correction notice): the inputs
-- CMS used to model each acute-care hospital's inpatient payment for the fiscal year. One row per
-- hospital CCN paid under the inpatient prospective payment system (about 3,075).
-- The file is tab-separated Windows-1252 text with a title line above the header.
-- Source data behind it: FY 2025 MedPAR claims (March 2026 update), the March 2026 Provider
-- Specific File and FY 2023/2024 cost reports.
-- The proxy readmissions factor in the file is deliberately not carried: HRRP has its own table.
WITH src AS (
  SELECT * FROM read_csv('{{raw}}/hfin/ipps_impact_fy2027.txt', delim = '\t', skip = 1, header = true,
    all_varchar = true, encoding = 'windows-1252')
  WHERE regexp_matches(trim("Provider Number"), '^[0-9A-Za-z]{6}$')
)
SELECT
  upper(trim("Provider Number")) AS ccn,
  CAST({{year}} AS SMALLINT) AS fiscal_year,
  nullif(trim("Geographic Labor Market Area"), '') AS cbsa,
  nullif(trim("Payment Labor Market Area"), '') AS payment_cbsa,
  nullif(trim("FIPS County Code"), '') AS county_fips,
  CAST(TRY_CAST("Region" AS INTEGER) AS SMALLINT) AS census_region,
  CASE trim(URGEO) WHEN 'LURBAN' THEN 'large urban' WHEN 'OURBAN' THEN 'other urban' WHEN 'RURAL' THEN 'rural' END AS urban_rural,
  CASE trim(URSPA) WHEN 'LURBAN' THEN 'large urban' WHEN 'OURBAN' THEN 'other urban' WHEN 'RURAL' THEN 'rural' END AS payment_urban_rural,
  nullif(trim(RECLASS), '') AS reclass_status,
  CAST(TRY_CAST("Provider Type" AS INTEGER) AS SMALLINT) AS provider_type_code,
  CASE TRY_CAST("Provider Type" AS INTEGER)
    WHEN 0 THEN 'IPPS'
    WHEN 7 THEN 'Rural Referral Center'
    WHEN 8 THEN 'Indian Health Service'
    WHEN 14 THEN 'Medicare Dependent Hospital'
    WHEN 15 THEN 'Medicare Dependent Hospital / Rural Referral Center'
    WHEN 16 THEN 'Sole Community Hospital'
    WHEN 17 THEN 'Sole Community Hospital / Rural Referral Center'
    WHEN 21 THEN 'Essential Access Community Hospital'
    WHEN 22 THEN 'Essential Access Community Hospital / Rural Referral Center'
  END AS provider_type,
  CASE trim("Ownership Control Type") WHEN 'G' THEN 'government' WHEN 'P' THEN 'proprietary' WHEN 'V' THEN 'voluntary non-profit' END AS control_type,
  TRY_CAST("FY 2027 Wage Index" AS DOUBLE) AS wage_index,
  TRY_CAST("CMIV44" AS DOUBLE) AS case_mix_index,
  TRY_CAST("TACMIV44" AS DOUBLE) AS transfer_adjusted_cmi,
  CAST(TRY_CAST("Bills" AS DOUBLE) AS INTEGER) AS medicare_cases,
  -- "A zero value may indicate unavailable or incomplete data" (file notes), so zero beds and census are NULL.
  CAST(nullif(TRY_CAST("Beds" AS DOUBLE), 0) AS INTEGER) AS beds,
  nullif(TRY_CAST("Average Daily Census" AS DOUBLE), 0) AS average_daily_census,
  TRY_CAST("Resident to Bed Ratio" AS DOUBLE) AS resident_to_bed_ratio,
  TRY_CAST("TCHOP" AS DOUBLE) AS ime_operating_adjustment,
  TRY_CAST("TCHCP" AS DOUBLE) AS ime_capital_adjustment,
  TRY_CAST("Resident to Bed Ratio" AS DOUBLE) > 0 AS is_teaching,
  TRY_CAST("DSHPCT" AS DOUBLE) AS dsh_patient_pct,
  TRY_CAST("DSHOPP" AS DOUBLE) AS dsh_operating_adjustment,
  TRY_CAST("DSHCPP" AS DOUBLE) AS dsh_capital_adjustment,
  TRY_CAST("UCP_ADJ" AS DOUBLE) AS uncompensated_care_factor,
  TRY_CAST("UCP Per Claim Amount" AS DOUBLE) AS uncompensated_care_per_claim,
  TRY_CAST("Operating CCR" AS DOUBLE) AS operating_ccr,
  TRY_CAST("Capital CCR" AS DOUBLE) AS capital_ccr,
  TRY_CAST("OUTFACT_F" AS DOUBLE) AS outlier_pct,
  -- Shares of days are fractions; two hospitals carry a Medicare share above 1 (1.83), which is no share at all.
  CASE WHEN TRY_CAST("Medicare Percentage" AS DOUBLE) BETWEEN 0 AND 1 THEN TRY_CAST("Medicare Percentage" AS DOUBLE) END AS medicare_day_share,
  CASE WHEN TRY_CAST("Medicaid Percentage" AS DOUBLE) BETWEEN 0 AND 1 THEN TRY_CAST("Medicaid Percentage" AS DOUBLE) END AS medicaid_day_share,
  TRY_CAST("Proxy Value Based Purchasing Adjustment Factor" AS DOUBLE) AS vbp_proxy_factor,
  TRY_CAST("Proxy Quality Reduction" AS INTEGER) = 1 AS quality_reporting_reduction,
  TRY_CAST("Proxy EHR Reduction" AS INTEGER) = 1 AS ehr_reduction,
  TRY_CAST("Low Volume Hospital Adjustment" AS DOUBLE) AS low_volume_adjustment,
  coalesce(trim("MDH Flag") = 'Y', false) AS is_medicare_dependent,
  TRY_CAST("HSP Rate" AS DOUBLE) AS hospital_specific_rate
FROM src
QUALIFY row_number() OVER (PARTITION BY upper(trim("Provider Number")) ORDER BY TRY_CAST("Bills" AS DOUBLE) DESC NULLS LAST) = 1
