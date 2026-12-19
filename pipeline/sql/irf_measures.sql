-- Inpatient Rehabilitation Facility - Provider Data (Care Compare):
-- one row per facility x reported measure code. Rows marked "Not Available" are left out
-- (absence means not reported, not zero). Numeric rows carry `score`; performance comparison
-- rows (*_COMP_PERF) carry `compared_to_national` ('better', 'worse', 'no different').
-- facility_id is the 6-character CCN and joins to facilities (facility_type = 'inpatient_rehab_facility').
WITH raw AS (
  SELECT
    upper(lpad(trim("CMS Certification Number (CCN)"), 6, '0')) AS facility_id,
    trim("Measure Code") AS measure_code,
    nullif(regexp_extract(trim("Measure Code"), '^(I_\d{3}_\d{2})', 1), '') AS measure_family,
    TRY_CAST(replace("Score", ',', '') AS DOUBLE) AS score,
    CASE
      WHEN "Score" ILIKE 'better%' THEN 'better'
      WHEN "Score" ILIKE 'worse%' THEN 'worse'
      WHEN "Score" ILIKE 'no different%' THEN 'no different'
    END AS compared_to_national,
    -- CMS writes '-' for no footnote.
    CASE WHEN trim("Footnote") NOT IN ('', '-') THEN trim("Footnote") END AS footnote,
    CAST(try_strptime(trim("Start Date"), '%m/%d/%Y') AS DATE) AS period_start,
    CAST(try_strptime(trim("End Date"), '%m/%d/%Y') AS DATE) AS period_end,
    CASE WHEN regexp_full_match(upper(trim("State")), '[A-Z]{2}') THEN upper(trim("State")) END AS state
  FROM read_csv('{{raw}}/fac/irf_provider_data.csv', header = true, all_varchar = true)
  WHERE nullif(trim("CMS Certification Number (CCN)"), '') IS NOT NULL
    AND nullif(trim("Measure Code"), '') IS NOT NULL
)
SELECT
  facility_id,
  measure_code,
  measure_family,
  score,
  compared_to_national,
  footnote,
  period_start,
  period_end,
  state
FROM raw
WHERE score IS NOT NULL OR compared_to_national IS NOT NULL
