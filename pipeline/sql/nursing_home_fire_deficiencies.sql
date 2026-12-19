-- Nursing home fire safety deficiencies from Care Compare "Fire Safety Deficiencies": one row per
-- citation (facility, survey date, tag) from the three most recent inspection cycles and from
-- complaint inspections of the last three years. Event date: survey_date.
-- Tag prefixes are K (Life Safety Code, e.g. K0321) and E (Emergency Preparedness, e.g. E0024).
-- Follows nursing_home_deficiencies exactly: clean DATE, normalized tag, A-L scope/severity grid.
-- facility_id is the CCN and joins to facilities and nursing_homes; rows are not filtered to them.
SELECT
  h."CMS Certification Number (CCN)" AS facility_id,
  TRY_CAST(h."Survey Date" AS DATE) AS survey_date,
  upper(trim(h."Deficiency Prefix")) || lpad(trim(h."Deficiency Tag Number"), 4, '0') AS tag,
  upper(trim(h."Deficiency Prefix")) AS tag_prefix,
  nullif(h."Deficiency Category", '') AS category,
  nullif(h."Deficiency Description", '') AS description,
  nullif(h."Scope Severity Code", '') AS scope_severity,
  -- The A to L grid: columns are scope (isolated, pattern, widespread), rows are severity.
  CASE WHEN h."Scope Severity Code" IN ('A', 'B', 'C') THEN 1 WHEN h."Scope Severity Code" IN ('D', 'E', 'F') THEN 2
       WHEN h."Scope Severity Code" IN ('G', 'H', 'I') THEN 3 WHEN h."Scope Severity Code" IN ('J', 'K', 'L') THEN 4 END::SMALLINT AS severity_level,
  CASE WHEN h."Scope Severity Code" IN ('A', 'D', 'G', 'J') THEN 'isolated' WHEN h."Scope Severity Code" IN ('B', 'E', 'H', 'K') THEN 'pattern'
       WHEN h."Scope Severity Code" IN ('C', 'F', 'I', 'L') THEN 'widespread' END AS scope,
  h."Scope Severity Code" IN ('J', 'K', 'L') AS immediate_jeopardy,
  nullif(h."Deficiency Corrected", '') AS correction_status,
  CASE WHEN TRY_CAST(h."Correction Date" AS DATE) >= DATE '2000-01-01' THEN TRY_CAST(h."Correction Date" AS DATE) END AS correction_date,
  TRY_CAST(h."Inspection Cycle" AS SMALLINT) AS inspection_cycle,
  h."Standard Deficiency" = 'Y' AS from_standard_survey,
  h."Complaint Deficiency" = 'Y' AS from_complaint,
  (h."Citation under IDR" = 'Y' OR h."Citation under IIDR" = 'Y') AS under_dispute,
  nullif(h."State", '') AS state
FROM read_csv('{{raw}}/risk/nh_fire_safety_citations.csv', header = true, all_varchar = true) h
