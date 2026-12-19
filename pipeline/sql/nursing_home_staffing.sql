-- Nursing home nurse and non-nurse staffing per facility and calendar quarter, rolled up from the
-- Payroll Based Journal "Daily Nurse Staffing" and "Daily Non-Nurse Staffing" files (one row per
-- facility and day; ~1.3M rows a quarter each, staying in the raw tier). Event date: quarter_start.
--
-- Hours per resident day = hours in the quarter / resident days in the quarter, where resident
-- days is the sum of the daily census (MDScensus). This is how CMS computes the staffing measures:
--   RN           = RN + RN with administrative duties + RN director of nursing
--   LPN          = LPN + LPN with administrative duties
--   aide         = certified nurse aide + nurse aide in training + medication aide
--   total_nurse  = RN + LPN + aide
--   PT           = PT + PT assistant + PT aide
--   OT           = OT + OT assistant + OT aide
--   SLP          = speech-language pathologist
--   therapy      = PT + OT + SLP + respiratory therapist + respiratory tech
--   activities   = therapeutic recreation specialist + qualified activities professional + other activities
--   social_work  = qualified social worker + other social worker + mental health services
--   admin        = administrator
--   medical      = medical director + other physician + PA + NP + clinical nurse specialist
--   total_non_nurse = therapy + activities + social_work + admin + medical + pharmacist + dietician + feeding assistant
-- Both files match 100% on (facility_id, quarter) with identical days_reported and resident_days.
-- facility_id is the CCN and joins to facilities and nursing_homes; rows are not filtered to them.
WITH daily_nurse AS (
  SELECT
    "PROVNUM" AS facility_id,
    "CY_Qtr" AS quarter,
    strptime("WorkDate", '%Y%m%d')::DATE AS work_date,
    TRY_CAST("MDScensus" AS DOUBLE) AS census,
    coalesce(TRY_CAST("Hrs_RN" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_RNadmin" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_RNDON" AS DOUBLE), 0) AS rn,
    coalesce(TRY_CAST("Hrs_RN_ctr" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_RNadmin_ctr" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_RNDON_ctr" AS DOUBLE), 0) AS rn_ctr,
    coalesce(TRY_CAST("Hrs_LPN" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_LPNadmin" AS DOUBLE), 0) AS lpn,
    coalesce(TRY_CAST("Hrs_LPN_ctr" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_LPNadmin_ctr" AS DOUBLE), 0) AS lpn_ctr,
    coalesce(TRY_CAST("Hrs_CNA" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_NAtrn" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_MedAide" AS DOUBLE), 0) AS aide,
    coalesce(TRY_CAST("Hrs_CNA_ctr" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_NAtrn_ctr" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_MedAide_ctr" AS DOUBLE), 0) AS aide_ctr
  FROM read_csv(
    ['{{raw}}/risk/pbj_nurse_2025q3.csv', '{{raw}}/risk/pbj_nurse_2025q4.csv', '{{raw}}/risk/pbj_nurse_2026q1.csv', '{{raw}}/risk/pbj_nurse_2026q2.csv'],
    header = true, all_varchar = true, union_by_name = true, encoding = 'windows-1252')
),
q_nurse AS (
  SELECT
    facility_id,
    quarter,
    count(*) AS days_reported,
    sum(census) AS resident_days,
    sum(rn) AS rn_hours, sum(lpn) AS lpn_hours, sum(aide) AS aide_hours,
    sum(rn + lpn + aide) AS total_nurse_hours,
    sum(rn_ctr) AS rn_contract_hours,
    sum(rn_ctr + lpn_ctr + aide_ctr) AS contract_nurse_hours,
    sum(census) FILTER (WHERE dayofweek(work_date) IN (0, 6)) AS weekend_resident_days,
    sum(rn + lpn + aide) FILTER (WHERE dayofweek(work_date) IN (0, 6)) AS weekend_nurse_hours
  FROM daily_nurse
  GROUP BY facility_id, quarter
),
daily_nonnurse AS (
  SELECT
    "PROVNUM" AS facility_id,
    "CY_Qtr" AS quarter,
    coalesce(TRY_CAST("Hrs_PT" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_PTasst" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_PTaide" AS DOUBLE), 0) AS pt,
    coalesce(TRY_CAST("Hrs_OT" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_OTasst" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_OTaide" AS DOUBLE), 0) AS ot,
    coalesce(TRY_CAST("Hrs_SpcLangPath" AS DOUBLE), 0) AS slp,
    coalesce(TRY_CAST("Hrs_RespTher" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_RespTech" AS DOUBLE), 0) AS resp,
    coalesce(TRY_CAST("Hrs_TherRecSpec" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_QualActvProf" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_OthActv" AS DOUBLE), 0) AS activities,
    coalesce(TRY_CAST("Hrs_QualSocWrk" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_OthSocWrk" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_MHSvc" AS DOUBLE), 0) AS social_work,
    coalesce(TRY_CAST("Hrs_Admin" AS DOUBLE), 0) AS admin,
    coalesce(TRY_CAST("Hrs_MedDir" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_OthMD" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_PA" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_NP" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_ClinNrsSpec" AS DOUBLE), 0) AS medical,
    coalesce(TRY_CAST("Hrs_Pharmacist" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_Dietician" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_FeedAsst" AS DOUBLE), 0) AS other_clin,
    coalesce(TRY_CAST("Hrs_Admin_ctr" AS DOUBLE), 0)
      + coalesce(TRY_CAST("Hrs_MedDir_ctr" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_OthMD_ctr" AS DOUBLE), 0)
      + coalesce(TRY_CAST("Hrs_PA_ctr" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_NP_ctr" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_ClinNrsSpec_ctr" AS DOUBLE), 0)
      + coalesce(TRY_CAST("Hrs_Pharmacist_ctr" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_Dietician_ctr" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_FeedAsst_ctr" AS DOUBLE), 0)
      + coalesce(TRY_CAST("Hrs_OT_ctr" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_OTasst_ctr" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_OTaide_ctr" AS DOUBLE), 0)
      + coalesce(TRY_CAST("Hrs_PT_ctr" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_PTasst_ctr" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_PTaide_ctr" AS DOUBLE), 0)
      + coalesce(TRY_CAST("Hrs_RespTher_ctr" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_RespTech_ctr" AS DOUBLE), 0)
      + coalesce(TRY_CAST("Hrs_SpcLangPath_ctr" AS DOUBLE), 0)
      + coalesce(TRY_CAST("Hrs_TherRecSpec_ctr" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_QualActvProf_ctr" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_OthActv_ctr" AS DOUBLE), 0)
      + coalesce(TRY_CAST("Hrs_QualSocWrk_ctr" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_OthSocWrk_ctr" AS DOUBLE), 0) + coalesce(TRY_CAST("Hrs_MHSvc_ctr" AS DOUBLE), 0) AS non_nurse_ctr
  FROM read_csv(
    ['{{raw}}/risk/pbj_nonnurse_2025q3.csv', '{{raw}}/risk/pbj_nonnurse_2025q4.csv', '{{raw}}/risk/pbj_nonnurse_2026q1.csv', '{{raw}}/risk/pbj_nonnurse_2026q2.csv'],
    -- The non-nurse files are not valid UTF-8 (facility names carry Windows-1252 bytes; 2026 Q2 fails without this).
    header = true, all_varchar = true, union_by_name = true, encoding = 'windows-1252')
),
q_nonnurse AS (
  SELECT
    facility_id,
    quarter,
    sum(pt) AS pt_hours,
    sum(ot) AS ot_hours,
    sum(slp) AS slp_hours,
    sum(pt + ot + slp + resp) AS therapy_hours,
    sum(activities) AS activities_hours,
    sum(social_work) AS social_work_hours,
    sum(admin) AS admin_hours,
    sum(medical) AS medical_hours,
    sum(pt + ot + slp + resp + activities + social_work + admin + medical + other_clin) AS total_non_nurse_hours,
    sum(non_nurse_ctr) AS contract_non_nurse_hours
  FROM daily_nonnurse
  GROUP BY facility_id, quarter
)
SELECT
  q.facility_id,
  q.quarter,
  make_date(left(q.quarter, 4)::INT, (right(q.quarter, 1)::INT - 1) * 3 + 1, 1) AS quarter_start,
  q.days_reported::INTEGER AS days_reported,
  round(q.resident_days)::INTEGER AS resident_days,
  round(q.resident_days / q.days_reported, 1) AS avg_daily_census,
  round(q.rn_hours, 1) AS rn_hours,
  round(q.lpn_hours, 1) AS lpn_hours,
  round(q.aide_hours, 1) AS aide_hours,
  round(q.total_nurse_hours, 1) AS total_nurse_hours,
  round(q.contract_nurse_hours, 1) AS contract_nurse_hours,
  round(q.rn_hours / nullif(q.resident_days, 0), 3) AS rn_hours_per_resident_day,
  round(q.lpn_hours / nullif(q.resident_days, 0), 3) AS lpn_hours_per_resident_day,
  round(q.aide_hours / nullif(q.resident_days, 0), 3) AS aide_hours_per_resident_day,
  round(q.total_nurse_hours / nullif(q.resident_days, 0), 3) AS total_nurse_hours_per_resident_day,
  round(q.weekend_nurse_hours / nullif(q.weekend_resident_days, 0), 3) AS weekend_nurse_hours_per_resident_day,
  round(100 * q.contract_nurse_hours / nullif(q.total_nurse_hours, 0), 2) AS contract_pct,
  round(100 * q.rn_contract_hours / nullif(q.rn_hours, 0), 2) AS rn_contract_pct,
  round(nn.pt_hours, 1) AS pt_hours,
  round(nn.ot_hours, 1) AS ot_hours,
  round(nn.slp_hours, 1) AS slp_hours,
  round(nn.therapy_hours, 1) AS therapy_hours,
  round(nn.activities_hours, 1) AS activities_hours,
  round(nn.social_work_hours, 1) AS social_work_hours,
  round(nn.admin_hours, 1) AS admin_hours,
  round(nn.medical_hours, 1) AS medical_hours,
  round(nn.total_non_nurse_hours, 1) AS total_non_nurse_hours,
  round(nn.contract_non_nurse_hours, 1) AS contract_non_nurse_hours,
  round(nn.therapy_hours / nullif(q.resident_days, 0), 3) AS therapy_hours_per_resident_day,
  round(nn.activities_hours / nullif(q.resident_days, 0), 3) AS activities_hours_per_resident_day,
  round(nn.social_work_hours / nullif(q.resident_days, 0), 3) AS social_work_hours_per_resident_day,
  round(nn.admin_hours / nullif(q.resident_days, 0), 3) AS admin_hours_per_resident_day,
  round(100 * nn.contract_non_nurse_hours / nullif(nn.total_non_nurse_hours, 0), 2) AS non_nurse_contract_pct
FROM q_nurse q
LEFT JOIN q_nonnurse nn USING (facility_id, quarter)
