-- Care Compare hospital measures in one tidy long table: one row per hospital × measure that has a score.
-- Seven CMS files are stacked. "Not Available" / "Not Applicable" / footnoted blanks never become a number:
-- a hospital × measure with no reported score is left out (absence means not reported, not zero).
WITH stacked AS (
  -- Mortality, complications and patient-safety indicators.
  SELECT "Facility ID" AS ccn, "Measure ID" AS measure_id, "Measure Name" AS measure_name,
    CASE WHEN "Measure ID" LIKE 'MORT_%' OR "Measure ID" = 'Hybrid_HWM' THEN 'mortality' ELSE 'safety' END AS domain,
    "Score" AS score, "Compared to National" AS compared, "Denominator" AS denominator, "Start Date" AS start_date, "End Date" AS end_date
  FROM read_csv('{{raw}}/care_complications.csv', header = true, all_varchar = true)
  UNION ALL
  -- Readmissions, return days and unplanned visits after outpatient procedures.
  SELECT "Facility ID", "Measure ID", "Measure Name", 'readmission', "Score", "Compared to National", "Denominator", "Start Date", "End Date"
  FROM read_csv('{{raw}}/care_unplanned.csv', header = true, all_varchar = true)
  UNION ALL
  -- Healthcare-associated infections: only the standardized infection ratio. The file's other rows per
  -- infection (confidence limits, observed and predicted cases, device days) are inputs to it.
  SELECT "Facility ID", "Measure ID", "Measure Name", 'infection', "Score", "Compared to National", NULL, "Start Date", "End Date"
  FROM read_csv('{{raw}}/care_infections.csv', header = true, all_varchar = true)
  WHERE "Measure ID" LIKE '%\_SIR' ESCAPE '\'
  UNION ALL
  -- Timely and effective care. Emergency department volume (EDV) is a word, not a number: it lives in hospital_quality.
  SELECT "Facility ID", "Measure ID", "Measure Name", 'timely_care', "Score", NULL, "Sample", "Start Date", "End Date"
  FROM read_csv('{{raw}}/care_timely.csv', header = true, all_varchar = true)
  WHERE "Measure ID" <> 'EDV'
  UNION ALL
  SELECT "Facility ID", "Measure ID", "Measure Name", 'spending', "Score", NULL, NULL, "Start Date", "End Date"
  FROM read_csv('{{raw}}/care_spending.csv', header = true, all_varchar = true)
  UNION ALL
  -- Patient survey (HCAHPS): star ratings (1 to 5) and the top-box answer percentages. Middle and bottom
  -- answer percentages and linear mean scores are left out; they restate the same answers.
  SELECT "Facility ID", "HCAHPS Measure ID", "HCAHPS Question", 'patient_experience',
    CASE WHEN "HCAHPS Measure ID" LIKE '%STAR_RATING' THEN "Patient Survey Star Rating" ELSE "HCAHPS Answer Percent" END,
    NULL, "Number of Completed Surveys", "Start Date", "End Date"
  FROM read_csv('{{raw}}/care_hcahps.csv', header = true, all_varchar = true)
  WHERE "HCAHPS Measure ID" LIKE '%STAR_RATING'
     OR "HCAHPS Measure ID" LIKE '%\_A\_P' ESCAPE '\'
     OR "HCAHPS Measure ID" LIKE '%\_Y\_P' ESCAPE '\'
     OR "HCAHPS Measure ID" IN ('H_HSP_RATING_9_10', 'H_RECMND_DY', 'H_CARE_STAY_Y_D_P')
)
SELECT
  upper(lpad(trim(ccn), 6, '0')) AS ccn,
  trim(measure_id) AS measure_id,
  any_value(trim(measure_name)) AS measure_name,
  any_value(domain) AS domain,
  any_value(TRY_CAST(replace(score, ',', '') AS DOUBLE)) AS score,
  -- CMS words the comparison four ways ("Better Than the National Rate", "... National Value",
  -- "... National Benchmark", "Better than expected"); they mean the same three things.
  any_value(CASE
    WHEN compared ILIKE 'better%' THEN 'better'
    WHEN compared ILIKE 'worse%' THEN 'worse'
    WHEN compared ILIKE 'no different%' THEN 'no different'
  END) AS compared_to_national,
  any_value(CAST(TRY_CAST(replace(denominator, ',', '') AS DOUBLE) AS INTEGER)) AS denominator,
  any_value(CAST(try_strptime(start_date, '%m/%d/%Y') AS DATE)) AS period_start,
  any_value(CAST(try_strptime(end_date, '%m/%d/%Y') AS DATE)) AS period_end
FROM stacked
WHERE TRY_CAST(replace(score, ',', '') AS DOUBLE) IS NOT NULL AND trim(ccn) <> ''
GROUP BY 1, 2
