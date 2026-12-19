-- Medicare Shared Savings Program ACOs: the organizations taking part in the current performance year, joined to
-- the latest published financial and quality results (the performance year before).
-- An ACO that has results but left the program before the current year is kept, with participating = false.
-- An ACO new this year has no results yet (NULL).
WITH org AS (
  SELECT *, string_split("aco_address", ',') AS addr
  FROM read_csv('{{raw}}/aco_orgs.csv', header = true, all_varchar = true)
),
res AS (
  SELECT * FROM read_csv('{{raw}}/aco_results.csv', header = true, all_varchar = true)
),
par AS (
  SELECT trim("ACO_ID") AS aco_id, count(DISTINCT trim("Par_LBN")) AS participants
  FROM read_csv('{{raw}}/aco_participants.csv', header = true, all_varchar = true)
  GROUP BY 1
)
SELECT
  coalesce(org.aco_id, res."ACO_ID") AS aco_id,
  trim(coalesce(org.aco_name, res."ACO_Name")) AS name,
  org.aco_id IS NOT NULL AS participating,
  nullif(trim(org.aco_service_area), '') AS service_area,
  CASE WHEN len(org.addr) >= 3 AND regexp_matches(trim(org.addr[-2]), '^[A-Z]{2}$') THEN trim(org.addr[-2]) END AS state,
  CASE WHEN len(org.addr) >= 3 AND regexp_matches(trim(org.addr[-2]), '^[A-Z]{2}$') THEN trim(org.addr[-3]) END AS city,
  CASE WHEN regexp_matches(trim(org.addr[-1]), '^[0-9]{5}') THEN left(trim(org.addr[-1]), 5) END AS zip5,
  nullif(trim(org.aco_address), '') AS address,
  CASE WHEN org.enhanced_track = '1' OR res."Current_Track" = 'EN' THEN 'ENHANCED'
       WHEN org.basic_track = '1' OR res."Current_Track" IS NOT NULL THEN 'BASIC' END AS track,
  CASE WHEN org.aco_id IS NOT NULL THEN nullif(nullif(org.basic_track_level, 'N/A'), '')
       WHEN res."Current_Track" IN ('A', 'B', 'C', 'D', 'E') THEN res."Current_Track" END AS basic_track_level,
  CASE WHEN org.high_revenue_aco = '1' THEN 'high' WHEN org.low_revenue_aco = '1' THEN 'low' END AS revenue_class,
  CASE WHEN org.prospective_assignment = '1' THEN 'prospective' WHEN org.retrospective_assignment = '1' THEN 'retrospective'
       ELSE lower(res."Assign_Type") END AS assignment,
  TRY_CAST(coalesce(org.agreement_period_num, res."Agreement_Period_Num") AS SMALLINT) AS agreement_period,
  CAST(try_strptime(org.initial_start_date, '%m/%d/%Y') AS DATE) AS initial_start_date,
  CAST(coalesce(try_strptime(org.current_start_date, '%m/%d/%Y'), try_strptime(res."Current_Start_Date", '%m/%d/%Y')) AS DATE) AS current_start_date,
  org."snf_3-day_rule_waiver" = '1' AS snf_waiver,
  nullif(trim(org.aco_public_reporting_website), '') AS website,
  nullif(trim(org.aco_exec_name), '') AS executive_name,
  nullif(lower(trim(org.aco_exec_email)), '') AS executive_email,
  nullif(trim(org.aco_exec_phone), '') AS executive_phone,
  nullif(trim(org.aco_medical_director_name), '') AS medical_director_name,
  CAST(par.participants AS INTEGER) AS participants,
  CASE WHEN res."ACO_ID" IS NOT NULL THEN CAST(2025 AS SMALLINT) END AS results_year,
  TRY_CAST(res."N_AB" AS INTEGER) AS assigned_benes,
  TRY_CAST(res."ABtotBnchmk" AS DOUBLE) AS benchmark,
  TRY_CAST(res."ABtotExp" AS DOUBLE) AS expenditures,
  TRY_CAST(res."GenSaveLoss" AS DOUBLE) AS generated_savings,
  TRY_CAST(res."EarnSaveLoss" AS DOUBLE) AS earned_savings,
  TRY_CAST(res."Sav_rate" AS DOUBLE) AS savings_rate,
  TRY_CAST(res."QualScore" AS DOUBLE) AS quality_score
FROM org
FULL JOIN res ON res."ACO_ID" = org.aco_id
LEFT JOIN par ON par.aco_id = coalesce(org.aco_id, res."ACO_ID")
