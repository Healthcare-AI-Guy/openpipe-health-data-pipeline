-- Hospital Readmissions Reduction Program (HRRP), fiscal year {{year}}: for each hospital and each of the six
-- conditions the program measures, how its 30-day readmissions compare with what was expected, and the payment
-- reduction CMS applies to the hospital for the fiscal year.
--
-- Two CMS files, joined on CCN and measure:
--   1. Care Compare "Hospital Readmissions Reduction Program": discharges, readmissions, predicted and expected
--      rates and the excess readmission ratio (ERR). It withholds a measure with fewer than 25 discharges ("N/A").
--   2. The IPPS final rule HRRP supplemental data file: per hospital the payment adjustment factor and payment
--      reduction percentage, and per measure the peer-group median ERR, the penalty indicator and the DRG payment
--      ratio. It carries the ERR and discharge count for small measures too, so those fill what Care Compare withholds.
--
-- The four hospital-level columns (payment_adjustment_factor, payment_reduction_pct, peer_group, dual_proportion) are
-- repeated on each of the hospital's six rows. A hospital in only one of the two files is kept with the rest NULL.
-- Neither file dates a penalty: the reduction applies to discharges in federal fiscal year {{year}} (from October 1 of the
-- year before). as_of is the day the Care Compare file was last modified.
WITH pdc AS (
  SELECT
    "Facility ID" AS ccn,
    nullif(trim("Facility Name"), '') AS facility_name,
    nullif(trim("State"), '') AS state,
    CASE "Measure Name"
      WHEN 'READM-30-AMI-HRRP' THEN 'AMI'
      WHEN 'READM-30-COPD-HRRP' THEN 'COPD'
      WHEN 'READM-30-HF-HRRP' THEN 'HF'
      WHEN 'READM-30-PN-HRRP' THEN 'PN'
      WHEN 'READM-30-CABG-HRRP' THEN 'CABG'
      WHEN 'READM-30-HIP-KNEE-HRRP' THEN 'HIP_KNEE'
    END AS measure,
    TRY_CAST("Number of Discharges" AS INTEGER) AS discharges,
    TRY_CAST("Excess Readmission Ratio" AS DOUBLE) AS err,
    TRY_CAST("Predicted Readmission Rate" AS DOUBLE) AS predicted_rate,
    TRY_CAST("Expected Readmission Rate" AS DOUBLE) AS expected_rate,
    TRY_CAST("Number of Readmissions" AS INTEGER) AS readmissions,
    CAST(try_strptime("Start Date", '%m/%d/%Y') AS DATE) AS period_start,
    CAST(try_strptime("End Date", '%m/%d/%Y') AS DATE) AS period_end
  FROM read_csv('{{raw}}/signals/hrrp.csv', header = true, all_varchar = true)
),
supp AS (
  SELECT *, trim(hospital_ccn) AS ccn
  FROM read_csv('{{raw}}/signals/hrrp_supplemental.txt', delim = '\t', skip = 1, header = true, all_varchar = true, normalize_names = true)
  -- the file ends with an "End of worksheet" line
  WHERE regexp_matches(trim(hospital_ccn), '^[0-9A-Z]{6}$')
),
hosp AS (
  SELECT ccn,
    TRY_CAST(payment_adjustment_factor AS DOUBLE) AS payment_adjustment_factor,
    TRY_CAST(replace(payment_reduction_percentage, '%', '') AS DOUBLE) AS payment_reduction_pct,
    TRY_CAST(peer_group_assignment AS SMALLINT) AS peer_group,
    TRY_CAST(dual_proportion AS DOUBLE) AS dual_proportion
  FROM supp
),
sm AS (
  SELECT ccn, 'AMI' AS measure, TRY_CAST(number_of_eligible_discharges_for_ami AS INTEGER) AS discharges, TRY_CAST(err_for_ami AS DOUBLE) AS err,
    TRY_CAST(peer_group_median_err_for_ami AS DOUBLE) AS peer_median_err, CASE penalty_indicator_for_ami WHEN 'Y' THEN true WHEN 'N' THEN false END AS penalized,
    TRY_CAST(drg_payment_ratio_for_ami AS DOUBLE) AS drg_payment_ratio
  FROM supp
  UNION ALL
  SELECT ccn, 'COPD' AS measure, TRY_CAST(number_of_eligible_discharges_for_copd AS INTEGER) AS discharges, TRY_CAST(err_for_copd AS DOUBLE) AS err,
    TRY_CAST(peer_group_median_err_for_copd AS DOUBLE) AS peer_median_err, CASE penalty_indicator_for_copd WHEN 'Y' THEN true WHEN 'N' THEN false END AS penalized,
    TRY_CAST(drg_payment_ratio_for_copd AS DOUBLE) AS drg_payment_ratio
  FROM supp
  UNION ALL
  SELECT ccn, 'HF' AS measure, TRY_CAST(number_of_eligible_discharges_for_hf AS INTEGER) AS discharges, TRY_CAST(err_for_hf AS DOUBLE) AS err,
    TRY_CAST(peer_group_median_err_for_hf AS DOUBLE) AS peer_median_err, CASE penalty_indicator_for_hf WHEN 'Y' THEN true WHEN 'N' THEN false END AS penalized,
    TRY_CAST(drg_payment_ratio_for_hf AS DOUBLE) AS drg_payment_ratio
  FROM supp
  UNION ALL
  SELECT ccn, 'PN' AS measure, TRY_CAST(number_of_eligible_discharges_for_pneumonia AS INTEGER) AS discharges, TRY_CAST(err_for_pneumonia AS DOUBLE) AS err,
    TRY_CAST(peer_group_median_err_for_pneumonia AS DOUBLE) AS peer_median_err, CASE penalty_indicator_for_pneumonia WHEN 'Y' THEN true WHEN 'N' THEN false END AS penalized,
    TRY_CAST(drg_payment_ratio_for_pneumonia AS DOUBLE) AS drg_payment_ratio
  FROM supp
  UNION ALL
  SELECT ccn, 'CABG' AS measure, TRY_CAST(number_of_eligible_discharges_for_cabg AS INTEGER) AS discharges, TRY_CAST(err_for_cabg AS DOUBLE) AS err,
    TRY_CAST(peer_group_median_err_for_cabg AS DOUBLE) AS peer_median_err, CASE penalty_indicator_for_cabg WHEN 'Y' THEN true WHEN 'N' THEN false END AS penalized,
    TRY_CAST(drg_payment_ratio_for_cabg AS DOUBLE) AS drg_payment_ratio
  FROM supp
  UNION ALL
  SELECT ccn, 'HIP_KNEE' AS measure, TRY_CAST(number_of_eligible_discharges_for_thatka AS INTEGER) AS discharges, TRY_CAST(err_for_thatka AS DOUBLE) AS err,
    TRY_CAST(peer_group_median_err_for_thatka AS DOUBLE) AS peer_median_err, CASE penalty_indicator_for_thatka WHEN 'Y' THEN true WHEN 'N' THEN false END AS penalized,
    TRY_CAST(drg_payment_ratio_for_thatka AS DOUBLE) AS drg_payment_ratio
  FROM supp
),
j AS (
  SELECT
    coalesce(pdc.ccn, sm.ccn) AS ccn,
    coalesce(pdc.measure, sm.measure) AS measure,
    pdc.facility_name, pdc.state,
    coalesce(sm.discharges, pdc.discharges) AS discharges,
    pdc.readmissions,
    coalesce(pdc.err, sm.err) AS excess_readmission_ratio,
    pdc.predicted_rate AS predicted_readmission_rate,
    pdc.expected_rate AS expected_readmission_rate,
    sm.peer_median_err AS peer_group_median_err,
    sm.penalized,
    sm.drg_payment_ratio,
    pdc.period_start, pdc.period_end
  FROM pdc
  FULL JOIN sm ON sm.ccn = pdc.ccn AND sm.measure = pdc.measure
  WHERE coalesce(pdc.measure, sm.measure) IS NOT NULL
)
SELECT
  j.ccn,
  j.measure,
  CASE j.measure
    WHEN 'AMI' THEN 'READM-30-AMI-HRRP'
    WHEN 'COPD' THEN 'READM-30-COPD-HRRP'
    WHEN 'HF' THEN 'READM-30-HF-HRRP'
    WHEN 'PN' THEN 'READM-30-PN-HRRP'
    WHEN 'CABG' THEN 'READM-30-CABG-HRRP'
    WHEN 'HIP_KNEE' THEN 'READM-30-HIP-KNEE-HRRP'
  END AS measure_id,
  CAST({{year}} AS SMALLINT) AS fiscal_year,
  j.facility_name,
  j.state,
  j.discharges,
  j.readmissions,
  j.excess_readmission_ratio,
  j.predicted_readmission_rate,
  j.expected_readmission_rate,
  j.peer_group_median_err,
  j.penalized,
  j.drg_payment_ratio,
  j.period_start,
  j.period_end,
  hosp.payment_adjustment_factor,
  hosp.payment_reduction_pct,
  hosp.peer_group,
  hosp.dual_proportion,
  CAST('{{released}}' AS DATE) AS as_of
FROM j
LEFT JOIN hosp ON hosp.ccn = j.ccn
