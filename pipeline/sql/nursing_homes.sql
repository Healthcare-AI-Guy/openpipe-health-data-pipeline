-- Nursing home detail from Care Compare "Provider Information": the star-rating components,
-- occupancy, staffing, inspection results and penalties. One row per nursing home in facilities.
-- Footnoted or missing figures are NULL (TRY_CAST of an empty field).
SELECT
  n."CMS Certification Number (CCN)" AS facility_id,
  nullif(n."Provider Type", '') AS program_participation,
  n."Provider Resides in Hospital" = 'Y' AS in_hospital,
  n."Continuing Care Retirement Community" = 'Y' AS is_ccrc,
  nullif(n."Special Focus Status", '') AS special_focus_status,
  n."Abuse Icon" = 'Y' AS abuse_icon,
  n."Provider Changed Ownership in Last 12 Months" = 'Y' AS changed_ownership_12mo,
  nullif(n."Chain ID", '') AS chain_id,
  TRY_CAST(n."Number of Facilities in Chain" AS INTEGER) AS chain_facilities,
  TRY_CAST(n."Chain Average Overall 5-star Rating" AS DOUBLE) AS chain_avg_overall_rating,
  TRY_CAST(n."Number of Certified Beds" AS INTEGER) AS certified_beds,
  TRY_CAST(n."Average Number of Residents per Day" AS DOUBLE) AS avg_residents_per_day,
  -- Residents per day over certified beds. Above 110% the bed count is stale (12 beds, 160 residents), so no rate is given.
  CASE WHEN TRY_CAST(n."Average Number of Residents per Day" AS DOUBLE) <= 1.1 * TRY_CAST(n."Number of Certified Beds" AS INTEGER)
       THEN round(100 * TRY_CAST(n."Average Number of Residents per Day" AS DOUBLE) / nullif(TRY_CAST(n."Number of Certified Beds" AS INTEGER), 0), 1) END AS occupancy_pct,
  TRY_CAST(n."Overall Rating" AS SMALLINT) AS overall_rating,
  TRY_CAST(n."Health Inspection Rating" AS SMALLINT) AS health_inspection_rating,
  TRY_CAST(n."Staffing Rating" AS SMALLINT) AS staffing_rating,
  TRY_CAST(n."QM Rating" AS SMALLINT) AS quality_rating,
  TRY_CAST(n."Long-Stay QM Rating" AS SMALLINT) AS long_stay_quality_rating,
  TRY_CAST(n."Short-Stay QM Rating" AS SMALLINT) AS short_stay_quality_rating,
  TRY_CAST(n."Reported RN Staffing Hours per Resident per Day" AS DOUBLE) AS rn_hours_per_resident_day,
  TRY_CAST(n."Reported LPN Staffing Hours per Resident per Day" AS DOUBLE) AS lpn_hours_per_resident_day,
  TRY_CAST(n."Reported Nurse Aide Staffing Hours per Resident per Day" AS DOUBLE) AS aide_hours_per_resident_day,
  TRY_CAST(n."Reported Total Nurse Staffing Hours per Resident per Day" AS DOUBLE) AS total_nurse_hours_per_resident_day,
  TRY_CAST(n."Total number of nurse staff hours per resident per day on the weekend" AS DOUBLE) AS weekend_nurse_hours_per_resident_day,
  TRY_CAST(n."Reported Physical Therapist Staffing Hours per Resident Per Day" AS DOUBLE) AS pt_hours_per_resident_day,
  TRY_CAST(n."Total nursing staff turnover" AS DOUBLE) AS nurse_turnover_pct,
  TRY_CAST(n."Registered Nurse turnover" AS DOUBLE) AS rn_turnover_pct,
  TRY_CAST(n."Number of administrators who have left the nursing home" AS INTEGER) AS administrator_departures,
  TRY_CAST(n."Rating Cycle 1 Standard Survey Health Date" AS DATE) AS last_inspection_date,
  TRY_CAST(n."Rating Cycle 1 Total Number of Health Deficiencies" AS INTEGER) AS health_deficiencies,
  TRY_CAST(n."Number of Citations from Infection Control Inspections" AS INTEGER) AS infection_control_citations,
  TRY_CAST(n."Number of Fines" AS INTEGER) AS fines,
  TRY_CAST(n."Total Amount of Fines in Dollars" AS DOUBLE) AS fines_amount,
  TRY_CAST(n."Number of Payment Denials" AS INTEGER) AS payment_denials,
  TRY_CAST(n."Total Number of Penalties" AS INTEGER) AS penalties
FROM read_csv('{{raw}}/fac/nh_provider_info.csv', header = true, all_varchar = true) n
WHERE n."CMS Certification Number (CCN)" IN (
  SELECT facility_id FROM read_parquet('{{parquet}}/facilities.parquet') WHERE facility_type = 'nursing_home'
)
