-- NPPES authorized official: the person each organization named as able to act for it when it
-- applied for its NPI. One row per active organization NPI that names one. Published business
-- contact data, self-reported and only as current as the organization's last registry update.
WITH src AS (
  SELECT *,
    upper(regexp_replace(trim("Authorized Official Title or Position"), '[^A-Za-z ]', ' ', 'g')) AS t
  FROM read_csv('{{raw}}/nppes/npidata.csv', header = true, all_varchar = true, parallel = true)
  WHERE "Entity Type Code" = '2'
    AND (nullif(trim("Authorized Official Last Name"), '') IS NOT NULL OR nullif(trim("Authorized Official First Name"), '') IS NOT NULL)
)
SELECT
  CAST("NPI" AS BIGINT) AS npi,
  trim(concat_ws(' ', nullif(trim("Authorized Official First Name"), ''), nullif(trim("Authorized Official Last Name"), ''))) AS name,
  nullif(trim("Authorized Official First Name"), '') AS first_name,
  nullif(trim("Authorized Official Last Name"), '') AS last_name,
  nullif(trim("Authorized Official Credential Text"), '') AS credentials,
  nullif(trim("Authorized Official Title or Position"), '') AS title,
  -- A coarse bucket of the free-text title; the first match wins. NULL when the title is blank.
  CASE
    WHEN nullif(trim(t), '') IS NULL THEN NULL
    WHEN regexp_matches(t, '\b(OWNER|CO OWNER|COOWNER|PROPRIETOR|PARTNER|MEMBER|SHAREHOLDER|PRINCIPAL)\b') THEN 'owner'
    WHEN regexp_matches(t, '\b(CEO|CHIEF EXECUTIVE)\b') THEN 'ceo'
    WHEN regexp_matches(t, '\b(CFO|CHIEF FINANCIAL|FINANCE|CONTROLLER|TREASURER)\b') THEN 'finance'
    WHEN regexp_matches(t, '\b(COO|CHIEF OPERATING|OPERATIONS)\b') THEN 'operations'
    WHEN regexp_matches(t, '\b(PRESIDENT|VP|CHAIRMAN|CHAIR)\b') THEN 'president'
    WHEN regexp_matches(t, '\b(ADMINISTRATOR|ADMIN|EXECUTIVE DIRECTOR)\b') THEN 'administrator'
    WHEN regexp_matches(t, '\b(CMO|CHIEF MEDICAL|MEDICAL DIRECTOR|PHYSICIAN|DOCTOR|MD|DDS|DMD|DPM|DENTIST|OPTOMETRIST|CHIROPRACTOR|PHARMACIST|NURSE PRACTITIONER|THERAPIST|PSYCHOLOGIST)\b') THEN 'clinician'
    WHEN regexp_matches(t, '\b(DIRECTOR|MANAGER|MGR|SUPERVISOR|COORDINATOR)\b') THEN 'manager'
    WHEN regexp_matches(t, '\b(CREDENTIALING|CREDENTIALLING|BILLING|COMPLIANCE|ENROLLMENT|SECRETARY|ASSISTANT)\b') THEN 'administrative'
    ELSE 'other'
  END AS title_group,
  nullif(regexp_replace(trim("Authorized Official Telephone Number"), '[^0-9]', '', 'g'), '') AS phone,
  CASE "Is Organization Subpart" WHEN 'Y' THEN true WHEN 'N' THEN false END AS is_subpart,
  nullif(trim("Parent Organization LBN"), '') AS parent_org_name,
  CAST(try_strptime("Last Update Date", '%m/%d/%Y') AS DATE) AS last_updated
FROM src
