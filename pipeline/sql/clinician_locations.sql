-- Doctors and Clinicians National Downloadable File (Care Compare):
-- one row per clinician x group practice (or solo) x practice location.
-- 36 rows in the source duplicate (NPI, org_pac_id, adrs_id) under two Ind_PAC_IDs; keep one row
-- per (npi, coalesce(group_pac_id, 0), address_id), preferring rows with credentials/school populated.
-- Graduation years outside 1940..2026 (48 keying errors such as 2036) become NULL.
-- Joins to providers on npi (99.996%) and to groups on group_pac_id (99.62%).
WITH dedup AS (
  SELECT
    CAST(trim("NPI") AS BIGINT) AS npi,
    TRY_CAST(trim("Ind_PAC_ID") AS BIGINT) AS ind_pac_id,
    nullif(trim("Cred"), '') AS credentials,
    CASE WHEN upper(trim("gndr")) IN ('M', 'F') THEN upper(trim("gndr")) END AS gender,
    nullif(trim("Med_sch"), '') AS medical_school,
    CASE WHEN TRY_CAST("Grd_yr" AS INTEGER) BETWEEN 1940 AND 2026 THEN TRY_CAST("Grd_yr" AS SMALLINT) END AS graduation_year,
    nullif(trim("pri_spec"), '') AS primary_specialty,
    nullif(trim("sec_spec_1"), '') AS secondary_specialty_1,
    nullif(trim("sec_spec_2"), '') AS secondary_specialty_2,
    nullif(trim("sec_spec_all"), '') AS secondary_specialties,
    coalesce(trim("Telehlth") = 'Y', false) AS telehealth,
    nullif(trim("Facility Name"), '') AS facility_name,
    TRY_CAST(trim("org_pac_id") AS BIGINT) AS group_pac_id,
    TRY_CAST("num_org_mem" AS INTEGER) AS group_member_count,
    nullif(trim("adr_ln_1"), '') AS address1,
    CASE WHEN trim("ln_2_sprs") = 'Y' THEN NULL ELSE nullif(trim("adr_ln_2"), '') END AS address2,
    nullif(trim("City/Town"), '') AS city,
    CASE WHEN regexp_full_match(upper(trim("State")), '[A-Z]{2}') THEN upper(trim("State")) END AS state,
    CASE WHEN length(regexp_replace(coalesce("ZIP Code", ''), '\D', '', 'g')) >= 5
         THEN left(regexp_replace("ZIP Code", '\D', '', 'g'), 5) END AS zip5,
    CASE WHEN length(regexp_replace(coalesce("Telephone Number", ''), '\D', '', 'g')) = 10
         THEN regexp_replace("Telephone Number", '\D', '', 'g') END AS phone,
    CASE trim("ind_assgn") WHEN 'Y' THEN true WHEN 'M' THEN false END AS accepts_medicare_assignment,
    CASE trim("grp_assgn") WHEN 'Y' THEN true WHEN 'M' THEN false END AS group_accepts_medicare_assignment,
    trim("adrs_id") AS address_id
  FROM read_csv('{{raw}}/dac/national_downloadable_file.csv', header = true, all_varchar = true)
  WHERE regexp_full_match(trim("NPI"), '\d{10}')
    AND nullif(trim("adrs_id"), '') IS NOT NULL
  QUALIFY row_number() OVER (
    PARTITION BY trim("NPI"), coalesce(trim("org_pac_id"), ''), trim("adrs_id")
    ORDER BY (nullif(trim("Cred"), '') IS NOT NULL) DESC, (nullif(trim("Med_sch"), '') IS NOT NULL) DESC, trim("Ind_enrl_ID") DESC
  ) = 1
)
SELECT
  row_number() OVER (ORDER BY npi, group_pac_id NULLS LAST, address_id)::BIGINT AS id,
  npi,
  ind_pac_id,
  credentials,
  gender,
  medical_school,
  graduation_year,
  primary_specialty,
  secondary_specialty_1,
  secondary_specialty_2,
  secondary_specialties,
  telehealth,
  facility_name,
  group_pac_id,
  group_member_count,
  address1,
  address2,
  city,
  state,
  zip5,
  phone,
  accepts_medicare_assignment,
  group_accepts_medicare_assignment,
  address_id
FROM dedup
