-- Quality Payment Program (QPP) Experience, performance year {{year}}: every clinician who was eligible for the Merit-based
-- Incentive Payment System (MIPS), with the final score and the payment adjustment CMS applies to their Medicare
-- Part B payments two years later (performance year 2024 sets payment year 2026).
-- One row per clinician and practice ("provider key"): a clinician who bills under two practices has two rows.
-- The file has no practice identifier (no TIN), no clinician name and no date.
--
-- What "medicare patients", "allowed charges" and "services" cover depends on how the clinician took part, and the
-- file does not say so on the row. Measured against medicare_provider (2024): for Individual participation the allowed
-- charges are the clinician's own (median 0.95x their Part B allowed amount); for Group participation they are the
-- whole practice's (median 235x), repeated on every clinician of the practice. charges_scope records which:
--   clinician    participation option Individual
--   practice     Group, Virtual Group or Subgroup
--   apm_entity   APM Entity (an ACO or other alternative payment model entity)
--
-- dollars_at_risk = -payment_adjustment_pct / 100 * allowed_charges when the adjustment is negative, and 0 when it is
-- zero or positive. It is an estimate of scale, not what CMS withholds: the adjustment is applied to Medicare's paid
-- amounts in the payment year, not to allowed charges (which include the patient's share) in the measurement period.
-- When charges_scope is not 'clinician' it is the practice's or entity's figure and repeats on each of its clinicians:
-- never sum it across rows without first keeping one row per practice.
SELECT
  "provider key" AS provider_key,
  TRY_CAST(npi AS BIGINT) AS npi,
  CAST({{year}} AS SMALLINT) AS performance_year,
  nullif(trim("practice state or us territory"), '') AS practice_state,
  TRY_CAST("practice size" AS INTEGER) AS practice_size,
  nullif(trim("clinician type"), '') AS clinician_type,
  nullif(trim("clinician specialty"), '') AS clinician_specialty,
  TRY_CAST("years in medicare" AS SMALLINT) AS years_in_medicare,
  nullif(trim("participation option"), '') AS participation_option,
  nullif(trim("reporting option"), '') AS reporting_option,
  lower("non-reporting") = 'true' AS non_reporting,
  lower("opted into mips") = 'true' AS opted_into_mips,
  lower("small practice status") = 'true' AS small_practice,
  lower("rural status") = 'true' AS rural,
  lower("health professional shortage area status") = 'true' AS shortage_area,
  lower("hospital-based status") = 'true' AS hospital_based,
  lower("facility-based status") = 'true' AS facility_based,
  lower("safety-net status") = 'true' AS safety_net,
  lower("extreme uncontrollable circumstance (euc)") = 'true' AS extreme_circumstance,
  TRY_CAST("medicare patients" AS INTEGER) AS medicare_patients,
  TRY_CAST("allowed charges" AS DOUBLE) AS allowed_charges,
  TRY_CAST(services AS BIGINT) AS services,
  CASE "participation option"
    WHEN 'Individual' THEN 'clinician'
    WHEN 'APM Entity' THEN 'apm_entity'
    WHEN 'Group' THEN 'practice' WHEN 'Virtual Group' THEN 'practice' WHEN 'Subgroup' THEN 'practice'
  END AS charges_scope,
  TRY_CAST("final score" AS DOUBLE) AS final_score,
  TRY_CAST("payment adjustment percentage" AS DOUBLE) AS payment_adjustment_pct,
  TRY_CAST("complex patient bonus" AS DOUBLE) AS complex_patient_bonus,
  TRY_CAST("quality category score" AS DOUBLE) AS quality_score,
  TRY_CAST("promoting interoperability (pi) category score" AS DOUBLE) AS pi_score,
  TRY_CAST("improvement activities (ia) category score" AS DOUBLE) AS ia_score,
  TRY_CAST("cost category score" AS DOUBLE) AS cost_score,
  CASE
    WHEN TRY_CAST("payment adjustment percentage" AS DOUBLE) IS NULL OR TRY_CAST("allowed charges" AS DOUBLE) IS NULL THEN NULL
    WHEN TRY_CAST("payment adjustment percentage" AS DOUBLE) < 0
      THEN round(-TRY_CAST("payment adjustment percentage" AS DOUBLE) / 100 * TRY_CAST("allowed charges" AS DOUBLE), 2)
    ELSE 0
  END AS dollars_at_risk,
  CAST('{{released}}' AS DATE) AS as_of
FROM read_csv('{{raw}}/signals/qpp_experience.csv', header = true, all_varchar = true)
WHERE TRY_CAST(npi AS BIGINT) IS NOT NULL
