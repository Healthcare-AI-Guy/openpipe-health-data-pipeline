-- Hospice detail from Care Compare: census, where care is delivered, diagnosis mix and the Hospice
-- Care Index ("Hospice - Provider Data", one row per hospice and measure, pivoted here), plus the
-- family caregiver survey ("Provider CAHPS Hospice Survey Data"). One row per hospice in facilities
-- that the listing covers. "Not Available" becomes NULL.
WITH m AS (
  SELECT "CMS Certification Number (CCN)" AS id, "Measure Code" AS code, TRY_CAST(replace("Score", ',', '') AS DOUBLE) AS score
  FROM read_csv('{{raw}}/fac/hospice_provider.csv', header = true, all_varchar = true)
),
quality AS (
  SELECT
    id,
    max(score) FILTER (WHERE code = 'Average_Daily_Census') AS avg_daily_census,
    max(score) FILTER (WHERE code = 'Care_Provided_Home') AS care_home_pct,
    max(score) FILTER (WHERE code = 'Care_Provided_Assisted_Living') AS care_assisted_living_pct,
    max(score) FILTER (WHERE code = 'Care_Provided_Nursing_Facility') AS care_nursing_facility_pct,
    max(score) FILTER (WHERE code = 'Care_Provided_Skilled_Nursing') AS care_skilled_nursing_pct,
    max(score) FILTER (WHERE code = 'Care_Provided_Inpatient_Hospice') AS care_inpatient_hospice_pct,
    max(score) FILTER (WHERE code = 'Care_Provided_Inpatient_Hospital') AS care_inpatient_hospital_pct,
    max(score) FILTER (WHERE code = 'Pct_Pts_w_Cancer') AS patients_cancer_pct,
    max(score) FILTER (WHERE code = 'Pct_Pts_w_Dementia') AS patients_dementia_pct,
    max(score) FILTER (WHERE code = 'Pct_Pts_w_Circ_Heart_Disease') AS patients_heart_disease_pct,
    max(score) FILTER (WHERE code = 'Pct_Pts_w_Resp_Disease') AS patients_respiratory_pct,
    max(score) FILTER (WHERE code = 'Pct_Pts_w_Stroke') AS patients_stroke_pct,
    max(score) FILTER (WHERE code = 'H_012_00_OBSERVED') AS hospice_care_index,
    max(score) FILTER (WHERE code = 'H_012_07_OBSERVED') AS spending_per_beneficiary,
    max(score) FILTER (WHERE code = 'H_011_01_OBSERVED') AS visits_last_days_pct,
    max(score) FILTER (WHERE code = 'H_008_01_OBSERVED') AS comprehensive_assessment_pct
  FROM m
  GROUP BY id
),
survey AS (
  SELECT
    "CMS Certification Number (CCN)" AS id,
    max(TRY_CAST(trim("Star Rating") AS SMALLINT)) FILTER (WHERE "Measure Code" = 'SUMMARY_STAR_RATING') AS family_survey_star_rating,
    max(TRY_CAST(trim("Score") AS DOUBLE)) FILTER (WHERE "Measure Code" = 'RATING_TBV') AS rated_9_or_10_pct,
    max(TRY_CAST(trim("Score") AS DOUBLE)) FILTER (WHERE "Measure Code" = 'RECOMMEND_TBV') AS would_recommend_pct
  FROM read_csv('{{raw}}/fac/hospice_cahps.csv', header = true, all_varchar = true)
  GROUP BY 1
)
SELECT
  g."CMS Certification Number (CCN)" AS facility_id,
  q.avg_daily_census,
  q.care_home_pct, q.care_assisted_living_pct, q.care_nursing_facility_pct, q.care_skilled_nursing_pct,
  q.care_inpatient_hospice_pct, q.care_inpatient_hospital_pct,
  q.patients_cancer_pct, q.patients_dementia_pct, q.patients_heart_disease_pct, q.patients_respiratory_pct, q.patients_stroke_pct,
  q.hospice_care_index, q.spending_per_beneficiary, q.visits_last_days_pct, q.comprehensive_assessment_pct,
  s.family_survey_star_rating, s.rated_9_or_10_pct, s.would_recommend_pct
FROM read_csv('{{raw}}/fac/hospice_general.csv', header = true, all_varchar = true) g
LEFT JOIN quality q ON q.id = g."CMS Certification Number (CCN)"
LEFT JOIN survey s ON s.id = g."CMS Certification Number (CCN)"
WHERE g."CMS Certification Number (CCN)" IN (
  SELECT facility_id FROM read_parquet('{{parquet}}/facilities.parquet') WHERE facility_type = 'hospice'
)
