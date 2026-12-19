-- Nursing home inspection dates from Care Compare "Inspection Dates": one row per facility x
-- survey date x survey type (standard health, complaint health, standard fire safety, complaint
-- fire safety, infection control) across the last three inspection cycles. Event date: survey_date.
-- facility_id is the CCN and joins to facilities and nursing_homes; rows are not filtered to them.
SELECT
  s."CMS Certification Number (CCN)" AS facility_id,
  TRY_CAST(s."Survey Date" AS DATE) AS survey_date,
  CASE s."Type of Survey"
    WHEN 'Health Standard' THEN 'health_standard'
    WHEN 'Health Complaint' THEN 'health_complaint'
    WHEN 'Fire Safety Standard' THEN 'fire_safety_standard'
    WHEN 'Fire Safety Complaint' THEN 'fire_safety_complaint'
    WHEN 'Infection Control' THEN 'infection_control'
    ELSE lower(replace(trim(s."Type of Survey"), ' ', '_'))
  END AS survey_type,
  TRY_CAST(s."Survey Cycle" AS SMALLINT) AS survey_cycle,
  nullif(trim(s."Survey Footnote"), '') AS survey_footnote
FROM read_csv('{{raw}}/risk/nh_survey_dates.csv', header = true, all_varchar = true) s
WHERE TRY_CAST(s."Survey Date" AS DATE) IS NOT NULL
