-- H-1B, H-1B1 and E-3 Labor Condition Applications (LCAs) decided in the fiscal year, from DOL's
-- disclosure data: one row per application, filed by a health care employer (NAICS 62) for a
-- clinical, health IT or health management occupation. Event date: decision_date.
-- pipeline/fetch/h1b-lca.ts already kept only NAICS 62 rows; this keeps the occupations:
--   clinical           SOC 29 (practitioners and technical), 31 (healthcare support), 21-101x counselors,
--                      21-102x social workers, 19-303x clinical and counseling psychologists
--   health_it          SOC 15 (computer and mathematical), 11-3021 computer and information systems managers
--   health_management  SOC 11-9111 medical and health services managers
-- Research scientists, finance, teaching and other occupations at these employers are left out.
-- An LCA is an employer's attestation before it petitions for a worker: it shows intent to hire or
-- retain, not that a visa was issued. One application can cover several positions.
-- Dates arrive as Excel serial numbers (days since 1899-12-30).
-- annual_wage puts the offered wage on a yearly footing: hourly x 2080, weekly x 52, bi-weekly x 26, monthly x 12.
-- A few filers key a yearly figure with the unit "Hour". When the scaled wage passes $2,000,000 and the keyed
-- figure is itself a plausible salary ($20,000 to $2,000,000), the keyed figure is used; otherwise it is NULL.
WITH src AS (
  SELECT
    *,
    CASE
      WHEN left("SOC_CODE", 2) IN ('29', '31') OR left("SOC_CODE", 6) IN ('21-101', '21-102', '19-303') THEN 'clinical'
      WHEN left("SOC_CODE", 2) = '15' OR left("SOC_CODE", 7) = '11-3021' THEN 'health_it'
      WHEN left("SOC_CODE", 7) = '11-9111' THEN 'health_management'
    END AS occupation_group,
    CASE "WAGE_UNIT_OF_PAY" WHEN 'Year' THEN 1 WHEN 'Hour' THEN 2080 WHEN 'Week' THEN 52 WHEN 'Bi-Weekly' THEN 26 WHEN 'Month' THEN 12 END AS wage_mult,
    CASE "PW_UNIT_OF_PAY" WHEN 'Year' THEN 1 WHEN 'Hour' THEN 2080 WHEN 'Week' THEN 52 WHEN 'Bi-Weekly' THEN 26 WHEN 'Month' THEN 12 END AS pw_mult
  FROM read_csv('{{raw}}/risk/h1b_lca_fy2026_naics62.csv', header = true, all_varchar = true)
)
SELECT
  "CASE_NUMBER" AS case_number,
  lower(replace(replace("CASE_STATUS", ' - ', '_'), ' ', '_')) AS case_status,
  "VISA_CLASS" AS visa_class,
  DATE '1899-12-30' + TRY_CAST("RECEIVED_DATE" AS INTEGER) AS received_date,
  DATE '1899-12-30' + TRY_CAST("DECISION_DATE" AS INTEGER) AS decision_date,
  DATE '1899-12-30' + TRY_CAST("BEGIN_DATE" AS INTEGER) AS begin_date,
  left(fiscal_quarter, 6)::VARCHAR AS fiscal_year,
  trim("EMPLOYER_NAME") AS employer_name,
  nullif(trim("TRADE_NAME_DBA"), '') AS trade_name,
  nullif(replace("EMPLOYER_FEIN", '-', ''), '') AS employer_ein,
  nullif(upper(trim("EMPLOYER_CITY")), '') AS employer_city,
  CASE WHEN regexp_matches("EMPLOYER_STATE", '^[A-Z]{2}$') THEN "EMPLOYER_STATE" END AS employer_state,
  "NAICS_CODE" AS naics_code,
  CASE left("NAICS_CODE", 3) WHEN '621' THEN 'ambulatory_care' WHEN '622' THEN 'hospital' WHEN '623' THEN 'nursing_residential_care' WHEN '624' THEN 'social_assistance' END AS employer_sector,
  trim("JOB_TITLE") AS job_title,
  "SOC_CODE" AS soc_code,
  "SOC_TITLE" AS soc_title,
  occupation_group,
  "FULL_TIME_POSITION" = 'Y' AS full_time,
  TRY_CAST("TOTAL_WORKER_POSITIONS" AS INTEGER) AS positions,
  TRY_CAST("NEW_EMPLOYMENT" AS INTEGER) AS new_positions,
  nullif(upper(trim("WORKSITE_CITY")), '') AS worksite_city,
  CASE WHEN regexp_matches("WORKSITE_STATE", '^[A-Z]{2}$') THEN "WORKSITE_STATE" END AS worksite_state,
  CASE WHEN regexp_matches("WORKSITE_POSTAL_CODE", '^[0-9]{5}') THEN left("WORKSITE_POSTAL_CODE", 5) END AS worksite_zip5,
  TRY_CAST("WAGE_RATE_OF_PAY_FROM" AS DOUBLE) AS wage_from,
  TRY_CAST("WAGE_RATE_OF_PAY_TO" AS DOUBLE) AS wage_to,
  lower("WAGE_UNIT_OF_PAY") AS wage_unit,
  CASE WHEN TRY_CAST("WAGE_RATE_OF_PAY_FROM" AS DOUBLE) * wage_mult <= 2000000 THEN round(TRY_CAST("WAGE_RATE_OF_PAY_FROM" AS DOUBLE) * wage_mult)
       WHEN TRY_CAST("WAGE_RATE_OF_PAY_FROM" AS DOUBLE) BETWEEN 20000 AND 2000000 THEN round(TRY_CAST("WAGE_RATE_OF_PAY_FROM" AS DOUBLE)) END AS annual_wage,
  CASE WHEN TRY_CAST("PREVAILING_WAGE" AS DOUBLE) * pw_mult <= 2000000 THEN round(TRY_CAST("PREVAILING_WAGE" AS DOUBLE) * pw_mult)
       WHEN TRY_CAST("PREVAILING_WAGE" AS DOUBLE) BETWEEN 20000 AND 2000000 THEN round(TRY_CAST("PREVAILING_WAGE" AS DOUBLE)) END AS prevailing_annual_wage,
  CASE WHEN "PW_WAGE_LEVEL" IN ('I', 'II', 'III', 'IV') THEN "PW_WAGE_LEVEL" END AS wage_level
FROM src
WHERE occupation_group IS NOT NULL
