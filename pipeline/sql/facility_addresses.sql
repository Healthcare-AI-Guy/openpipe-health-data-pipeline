WITH sites AS (
  SELECT DISTINCT "ENROLLMENT ID" AS enrollment_id, "ADDRESS LINE 1" AS address, "ADDRESS LINE 2" AS address2,
    "CITY" AS city, "STATE" AS state, "ZIP CODE" AS postal_code, "PRACTICE LOCATION TYPE" AS location_type,
    "LOCATION OTHER TYPE TEXT" AS other_type
  FROM read_csv('{{raw}}/supplement/*_Additional_Addresses_*.csv', header=true, all_varchar=true, union_by_name=true, encoding='windows-1252')
)
SELECT *, row_number() OVER (PARTITION BY enrollment_id ORDER BY sites)::INTEGER AS site_number
FROM sites
