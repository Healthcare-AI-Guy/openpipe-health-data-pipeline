-- Nursing home chains from "Nursing Home Chain Performance Measures": one row per chain (CMS calls
-- them affiliated entities), with its size, ownership mix, average ratings, staffing, turnover,
-- penalties and a few resident outcome averages. A monthly snapshot: this table has no event date.
-- The file's first row is the national total (no Chain ID) and is left out.
-- chain_id is the "Chain ID" of Care Compare and joins to nursing_homes.chain_id.
SELECT
  c."Chain ID" AS chain_id,
  c."Chain" AS chain_name,
  TRY_CAST(c."Number of facilities" AS INTEGER) AS facilities,
  TRY_CAST(c."Number of states and territories with operations" AS INTEGER) AS states,
  TRY_CAST(c."Number of Special Focus Facilities (SFF)" AS INTEGER) AS special_focus_facilities,
  TRY_CAST(c."Number of SFF candidates" AS INTEGER) AS special_focus_candidates,
  TRY_CAST(c."Number of facilities with an abuse icon" AS INTEGER) AS abuse_icon_facilities,
  TRY_CAST(c."Percentage of facilities with an abuse icon" AS DOUBLE) AS abuse_icon_pct,
  TRY_CAST(c."Percent of facilities classified as for-profit" AS DOUBLE) AS for_profit_pct,
  TRY_CAST(c."Percent of facilities classified as non-profit" AS DOUBLE) AS non_profit_pct,
  TRY_CAST(c."Percent of facilities classified as government-owned" AS DOUBLE) AS government_pct,
  TRY_CAST(c."Average overall 5-star rating" AS DOUBLE) AS avg_overall_rating,
  TRY_CAST(c."Average health inspection rating" AS DOUBLE) AS avg_health_inspection_rating,
  TRY_CAST(c."Average staffing rating" AS DOUBLE) AS avg_staffing_rating,
  TRY_CAST(c."Average quality rating" AS DOUBLE) AS avg_quality_rating,
  TRY_CAST(c."Average total nurse hours per resident day" AS DOUBLE) AS avg_nurse_hours_per_resident_day,
  TRY_CAST(c."Average total weekend nurse hours per resident day" AS DOUBLE) AS avg_weekend_nurse_hours_per_resident_day,
  TRY_CAST(c."Average total Registered Nurse hours per resident day" AS DOUBLE) AS avg_rn_hours_per_resident_day,
  TRY_CAST(c."Average total nursing staff turnover percentage" AS DOUBLE) AS avg_nurse_turnover_pct,
  TRY_CAST(c."Average Registered Nurse turnover percentage" AS DOUBLE) AS avg_rn_turnover_pct,
  TRY_CAST(c."Average number of administrators who have left the nursing home" AS DOUBLE) AS avg_administrator_departures,
  TRY_CAST(c."Total number of fines" AS INTEGER) AS fines,
  TRY_CAST(c."Total amount of fines in dollars" AS DOUBLE) AS fines_amount,
  TRY_CAST(c."Average amount of fines in dollars" AS DOUBLE) AS avg_fines_amount,
  TRY_CAST(c."Total number of payment denials" AS INTEGER) AS payment_denials,
  TRY_CAST(c."Average percentage of short-stay residents who were re-hospitalized after a nursing home admission" AS DOUBLE) AS short_stay_rehospitalized_pct,
  TRY_CAST(c."Average number of hospitalizations per 1,000 long-stay resident days" AS DOUBLE) AS long_stay_hospitalizations_per_1000_days,
  TRY_CAST(c."Average percentage of long-stay residents who received an antipsychotic medication" AS DOUBLE) AS long_stay_antipsychotic_pct,
  TRY_CAST(c."Average percentage of long-stay residents with pressure ulcers" AS DOUBLE) AS long_stay_pressure_ulcer_pct,
  TRY_CAST(c."Average percentage of long-stay residents experiencing one or more falls with major injury" AS DOUBLE) AS long_stay_falls_with_injury_pct
FROM read_csv('{{raw}}/risk/nh_chain_performance.csv', header = true, all_varchar = true) c
WHERE nullif(c."Chain ID", '') IS NOT NULL
