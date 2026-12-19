-- HRSA Health Center Program service delivery sites: what the unified facilities table has no column for.
-- One row per active site in facilities (facility_type = 'health_center_site').
SELECT
  "BPHC Assigned Number" AS facility_id,
  nullif(trim("Health Center Number"), '') AS health_center_number,
  nullif(trim("Health Center Name"), '') AS health_center_name,
  "Health Center Type" LIKE '%Look-Alike%' AS is_look_alike,
  nullif(trim("Health Center Location Type Description"), '') AS location_type,
  nullif(trim("Health Center Service Delivery Site Location Setting Description"), '') AS setting,
  nullif(trim("Health Center Operator Description"), '') AS operated_by,
  nullif(nullif(trim("Health Center Operational Schedule Description"), ''), 'Unknown') AS schedule,
  TRY_CAST("Operating Hours per Week" AS DOUBLE) AS hours_per_week,
  nullif(lower(trim("Site Web Address")), '') AS website,
  nullif(trim("Grantee Organization Type Description"), '') AS organization_type,
  nullif(trim("Health Center Organization City"), '') AS organization_city,
  CASE WHEN regexp_full_match(trim("Health Center Organization State"), '[A-Z]{2}') THEN trim("Health Center Organization State") END AS organization_state,
  nullif(trim("Congressional District Code"), '') AS congressional_district
FROM read_csv('{{raw}}/fac/hrsa_sites.csv', header = true, all_varchar = true, null_padding = true)
WHERE "BPHC Assigned Number" IN (
  SELECT facility_id FROM read_parquet('{{parquet}}/facilities.parquet') WHERE facility_type = 'health_center_site'
)
