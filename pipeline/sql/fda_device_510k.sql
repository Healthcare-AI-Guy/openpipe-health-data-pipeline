-- FDA 510(k) Premarket Notification Clearances (openFDA bulk export).
-- One row per K-number clearance since 1976.
SELECT
  upper(trim(k_number)) AS k_number,
  nullif(trim(applicant), '') AS applicant,
  nullif(trim(device_name), '') AS device_name,
  nullif(upper(trim(product_code)), '') AS product_code,
  nullif(trim(device_class), '') AS device_class,
  nullif(trim(medical_specialty_description), '') AS medical_specialty,
  nullif(upper(trim(advisory_committee)), '') AS advisory_committee,
  nullif(trim(advisory_committee_description), '') AS advisory_committee_name,
  nullif(trim(regulation_number), '') AS regulation_number,
  nullif(trim(clearance_type), '') AS clearance_type,
  nullif(upper(trim(decision_code)), '') AS decision_code,
  nullif(trim(decision_description), '') AS decision_description,
  TRY_CAST(date_received AS DATE) AS date_received,
  TRY_CAST(decision_date AS DATE) AS decision_date,
  CASE upper(trim(coalesce(expedited_review_flag, ''))) WHEN 'Y' THEN true WHEN 'N' THEN false END AS expedited_review,
  CASE upper(trim(coalesce(third_party_flag, ''))) WHEN 'Y' THEN true WHEN 'N' THEN false END AS third_party,
  nullif(trim(city), '') AS city,
  CASE WHEN length(trim(coalesce(state, ''))) = 2 AND upper(trim(state)) ~ '^[A-Z]{2}$' THEN upper(trim(state)) END AS state,
  CASE
    WHEN upper(trim(coalesce(country_code, ''))) = 'US'
     AND length(regexp_replace(coalesce(postal_code, ''), '[^0-9]', '', 'g')) >= 5
    THEN left(regexp_replace(postal_code, '[^0-9]', '', 'g'), 5)
  END AS zip5,
  CASE WHEN length(trim(coalesce(country_code, ''))) = 2 THEN upper(trim(country_code)) END AS country_code
FROM read_ndjson('{{raw}}/fda/device_510k.ndjson')
WHERE nullif(trim(k_number), '') IS NOT NULL
QUALIFY row_number() OVER (PARTITION BY upper(trim(k_number)) ORDER BY TRY_CAST(decision_date AS DATE) DESC NULLS LAST) = 1
