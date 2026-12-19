-- Nursing home survey summary from Care Compare "Survey Summary": one row per facility x
-- inspection cycle (1 = most recent, 2 = prior, 3 = oldest) with health and fire safety survey
-- dates and deficiency counts by category. Event date: health_survey_date (or fire_safety_survey_date).
-- facility_id is the CCN and joins to facilities and nursing_homes; rows are not filtered to them.
SELECT
  s."CMS Certification Number (CCN)" AS facility_id,
  TRY_CAST(s."Inspection Cycle" AS SMALLINT) AS inspection_cycle,
  TRY_CAST(s."Health Survey Date" AS DATE) AS health_survey_date,
  TRY_CAST(s."Fire Safety Survey Date" AS DATE) AS fire_safety_survey_date,
  nullif(trim(s."Survey Footnote"), '') AS survey_footnote,
  TRY_CAST(s."Total Number of Health Deficiencies" AS INTEGER) AS total_health_deficiencies,
  TRY_CAST(s."Total Number of Fire Safety Deficiencies" AS INTEGER) AS total_fire_safety_deficiencies,
  TRY_CAST(s."Count of Freedom from Abuse and Neglect and Exploitation Deficiencies" AS INTEGER) AS abuse_neglect_deficiencies,
  TRY_CAST(s."Count of Quality of Life and Care Deficiencies" AS INTEGER) AS quality_of_life_deficiencies,
  TRY_CAST(s."Count of Resident Assessment and Care Planning Deficiencies" AS INTEGER) AS resident_assessment_deficiencies,
  TRY_CAST(s."Count of Nursing and Physician Services Deficiencies" AS INTEGER) AS nursing_physician_deficiencies,
  TRY_CAST(s."Count of Resident Rights Deficiencies" AS INTEGER) AS resident_rights_deficiencies,
  TRY_CAST(s."Count of Nutrition and Dietary Deficiencies" AS INTEGER) AS nutrition_dietary_deficiencies,
  TRY_CAST(s."Count of Pharmacy Service Deficiencies" AS INTEGER) AS pharmacy_deficiencies,
  TRY_CAST(s."Count of Environmental Deficiencies" AS INTEGER) AS environmental_deficiencies,
  TRY_CAST(s."Count of Administration Deficiencies" AS INTEGER) AS administration_deficiencies,
  TRY_CAST(s."Count of Infection Control Deficiencies" AS INTEGER) AS infection_control_deficiencies,
  TRY_CAST(s."Count of Emergency Preparedness Deficiencies" AS INTEGER) AS emergency_preparedness_deficiencies,
  TRY_CAST(s."Count of Automatic Sprinkler Systems Deficiencies" AS INTEGER) AS sprinkler_deficiencies,
  TRY_CAST(s."Count of Fire Alarm Systems Deficiencies" AS INTEGER) AS fire_alarm_deficiencies,
  TRY_CAST(s."Count of Egress Deficiencies" AS INTEGER) AS egress_deficiencies,
  TRY_CAST(s."Count of Electrical Deficiencies" AS INTEGER) AS electrical_deficiencies,
  TRY_CAST(s."Count of Smoke Deficiencies" AS INTEGER) AS smoke_deficiencies,
  TRY_CAST(s."Count of Emergency Plans and Fire Drills Deficiencies" AS INTEGER) AS fire_drills_deficiencies,
  nullif(trim(s."State"), '') AS state
FROM read_csv('{{raw}}/risk/nh_survey_summary.csv', header = true, all_varchar = true) s
WHERE nullif(trim(s."CMS Certification Number (CCN)"), '') IS NOT NULL
  AND TRY_CAST(s."Inspection Cycle" AS SMALLINT) IS NOT NULL
