-- Revoked Medicare Providers and Suppliers: one row per Medicare enrollment CMS revoked whose
-- re-enrollment bar has not yet expired. Event date: revocation_date.
-- A provider with several enrollments has several rows; NPI is NULL for a few enrollments.
-- revocation_reasons keeps the file's text: one or more "42 CFR 424.535(a)(n) reason" entries
-- separated by semicolons. reason_count is how many.
SELECT
  r."ENRLMT_ID" AS enrollment_id,
  CASE WHEN regexp_matches(r."NPI", '^[1-9][0-9]{9}$') THEN r."NPI"::BIGINT END AS npi,
  CASE WHEN nullif(trim(r."ORG_NAME"), '') IS NOT NULL THEN 'organization' ELSE 'individual' END AS entity_type,
  coalesce(nullif(trim(r."ORG_NAME"), ''), nullif(trim(concat_ws(' ', r."FIRST_NAME", r."MDL_NAME", r."LAST_NAME")), ''), 'UNKNOWN') AS name,
  nullif(trim(r."LAST_NAME"), '') AS last_name,
  nullif(trim(r."FIRST_NAME"), '') AS first_name,
  nullif(trim(r."ORG_NAME"), '') AS organization_name,
  r."MULTIPLE_NPI_FLAG" = 'Y' AS multiple_npis,
  CASE WHEN regexp_matches(r."STATE_CD", '^[A-Z]{2}$') THEN r."STATE_CD" END AS state,
  nullif(trim(r."PROVIDER_TYPE_DESC"), '') AS provider_type,
  nullif(trim(r."REVOCATION_RSN"), '') AS revocation_reasons,
  len(string_split(nullif(trim(r."REVOCATION_RSN"), ''), ';'))::SMALLINT AS reason_count,
  r."REVOCATION_RSN" ILIKE '%Felon%' AS felony,
  r."REVOCATION_RSN" ILIKE '%Exclusion%' AS exclusion_related,
  CAST(try_strptime(r."REVOCATION_EFCTV_DT", '%m/%d/%Y') AS DATE) AS revocation_date,
  CAST(try_strptime(r."REENROLLMENT_BAR_EXPRTN_DT", '%m/%d/%Y') AS DATE) AS reenrollment_bar_end_date
FROM read_csv('{{raw}}/risk/medicare_revocations.csv', header = true, all_varchar = true) r
