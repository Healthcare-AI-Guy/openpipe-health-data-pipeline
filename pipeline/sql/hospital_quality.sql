-- One row per hospital in Care Compare: Hospital General Information (type, ownership, overall star
-- rating, how many measures beat or trail the national rate) plus the headline figures pivoted out of
-- hospital_measures. CMS writes "Not Available" where it has no value; every such cell is NULL here.
WITH gen AS (
  SELECT * FROM read_csv('{{raw}}/care_general.csv', header = true, all_varchar = true)
  WHERE trim("Facility ID") <> ''
  QUALIFY row_number() OVER (PARTITION BY upper(lpad(trim("Facility ID"), 6, '0')) ORDER BY "Facility Name") = 1
),
survey AS (
  -- Survey count and response rate repeat on every HCAHPS row of a hospital; read them off the summary row.
  SELECT upper(lpad(trim("Facility ID"), 6, '0')) AS ccn,
    any_value(CAST(TRY_CAST("Number of Completed Surveys" AS DOUBLE) AS INTEGER)) AS surveys,
    any_value(TRY_CAST("Survey Response Rate Percent" AS DOUBLE)) AS response_rate
  FROM read_csv('{{raw}}/care_hcahps.csv', header = true, all_varchar = true)
  WHERE "HCAHPS Measure ID" = 'H_STAR_RATING'
  GROUP BY 1
),
edv AS (
  SELECT upper(lpad(trim("Facility ID"), 6, '0')) AS ccn, any_value(lower(trim("Score"))) AS ed_volume
  FROM read_csv('{{raw}}/care_timely.csv', header = true, all_varchar = true)
  WHERE "Measure ID" = 'EDV' AND lower(trim("Score")) IN ('low', 'medium', 'high', 'very high')
  GROUP BY 1
),
m AS (
  SELECT ccn,
    max(score) FILTER (WHERE measure_id = 'H_STAR_RATING') AS hcahps_star,
    max(score) FILTER (WHERE measure_id = 'H_RECMND_DY') AS recommend_pct,
    max(score) FILTER (WHERE measure_id = 'H_HSP_RATING_9_10') AS rating_9_10_pct,
    max(score) FILTER (WHERE measure_id = 'Hybrid_HWR') AS readmission_rate,
    max(score) FILTER (WHERE measure_id = 'Hybrid_HWM') AS mortality_rate,
    max(score) FILTER (WHERE measure_id = 'PSI_90') AS psi_90,
    max(score) FILTER (WHERE measure_id = 'HAI_1_SIR') AS clabsi_sir,
    max(score) FILTER (WHERE measure_id = 'HAI_2_SIR') AS cauti_sir,
    max(score) FILTER (WHERE measure_id = 'HAI_5_SIR') AS mrsa_sir,
    max(score) FILTER (WHERE measure_id = 'HAI_6_SIR') AS cdiff_sir,
    max(score) FILTER (WHERE measure_id = 'OP_18b') AS ed_median_minutes,
    max(score) FILTER (WHERE measure_id = 'OP_22') AS left_without_being_seen_pct,
    max(score) FILTER (WHERE measure_id = 'SEP_1') AS sepsis_care_pct,
    max(score) FILTER (WHERE measure_id = 'MSPB-1') AS spending_ratio
  FROM read_parquet('{{parquet}}/hospital_measures.parquet')
  GROUP BY 1
)
SELECT
  upper(lpad(trim(gen."Facility ID"), 6, '0')) AS ccn,
  nullif(trim(gen."Hospital Type"), '') AS hospital_type,
  nullif(trim(gen."Hospital Ownership"), '') AS ownership_type,
  CASE trim(gen."Emergency Services") WHEN 'Yes' THEN true WHEN 'No' THEN false END AS has_emergency_services,
  -- CMS prints Y for hospitals that meet the designation and leaves every other hospital blank, so
  -- this is true or NULL, never false: a blank does not say the hospital was assessed and failed.
  CASE WHEN trim(gen."Meets criteria for birthing friendly designation") = 'Y' THEN true END AS is_birthing_friendly,
  CAST(TRY_CAST(gen."Hospital overall rating" AS INTEGER) AS SMALLINT) AS overall_rating,
  CAST(TRY_CAST(gen."Count of MORT Measures Better" AS INTEGER) AS SMALLINT) AS mortality_measures_better,
  CAST(TRY_CAST(gen."Count of MORT Measures Worse" AS INTEGER) AS SMALLINT) AS mortality_measures_worse,
  CAST(TRY_CAST(gen."Count of Safety Measures Better" AS INTEGER) AS SMALLINT) AS safety_measures_better,
  CAST(TRY_CAST(gen."Count of Safety Measures Worse" AS INTEGER) AS SMALLINT) AS safety_measures_worse,
  CAST(TRY_CAST(gen."Count of READM Measures Better" AS INTEGER) AS SMALLINT) AS readmission_measures_better,
  CAST(TRY_CAST(gen."Count of READM Measures Worse" AS INTEGER) AS SMALLINT) AS readmission_measures_worse,
  CAST(m.hcahps_star AS SMALLINT) AS hcahps_star,
  survey.surveys AS hcahps_surveys,
  survey.response_rate AS hcahps_response_rate,
  m.recommend_pct,
  m.rating_9_10_pct,
  m.readmission_rate,
  m.mortality_rate,
  m.psi_90,
  m.clabsi_sir,
  m.cauti_sir,
  m.mrsa_sir,
  m.cdiff_sir,
  edv.ed_volume,
  m.ed_median_minutes,
  m.left_without_being_seen_pct,
  m.sepsis_care_pct,
  m.spending_ratio
FROM gen
LEFT JOIN m ON m.ccn = upper(lpad(trim(gen."Facility ID"), 6, '0'))
LEFT JOIN survey ON survey.ccn = upper(lpad(trim(gen."Facility ID"), 6, '0'))
LEFT JOIN edv ON edv.ccn = upper(lpad(trim(gen."Facility ID"), 6, '0'))
