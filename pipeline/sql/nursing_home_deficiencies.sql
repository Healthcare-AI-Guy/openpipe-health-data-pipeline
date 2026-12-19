-- Nursing home health deficiencies from Care Compare "Health Deficiencies": one row per citation
-- (facility, survey date, F-tag) from the three most recent inspection cycles and from complaint
-- and infection control inspections of the last three years. Event date: survey_date.
-- Every row in the file is a health survey with prefix F, so the tag alone identifies the rule.
-- A correction date before 2000 is a keying error in the source (1902 appears) and becomes NULL.
-- facility_id is the CCN and joins to facilities and nursing_homes; rows are not filtered to them.
SELECT
  h."CMS Certification Number (CCN)" AS facility_id,
  TRY_CAST(h."Survey Date" AS DATE) AS survey_date,
  h."Deficiency Prefix" || h."Deficiency Tag Number" AS tag,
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
  h."Infection Control Inspection Deficiency" = 'Y' AS from_infection_control_inspection,
  (h."Citation under IDR" = 'Y' OR h."Citation under IIDR" = 'Y') AS under_dispute,
  nullif(h."State", '') AS state
FROM read_csv('{{raw}}/risk/nh_health_citations.csv', header = true, all_varchar = true) h
