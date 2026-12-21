WITH enrollments AS (
  FROM read_parquet('{{parquet}}/facility_enrollments.parquet')
), evidence AS (
  SELECT facility_type, facility_id, enrollment_id, npi, 'PECOS' AS source FROM enrollments
  UNION ALL
  SELECT DISTINCT facility_type, facility_id, enrollment_id, a."NPI"::BIGINT, 'PECOS additional'
  FROM read_csv('{{raw}}/supplement/*_Additional_NPIs_*.csv', header=true, all_varchar=true) a
  JOIN enrollments e ON e.enrollment_id=a."ENROLLMENT ID" AND e.npi<>a."NPI"::BIGINT
  UNION ALL
  SELECT DISTINCT 'ambulatory_surgery_center', "Facility ID", NULL, try_cast("NPI" AS BIGINT), 'Care Compare'
  FROM read_csv('{{raw}}/fac/asc_facility.csv', header=true, all_varchar=true)
), summaries AS (
  SELECT 'hospital' AS facility_type, ccn AS facility_id, npi FROM read_parquet('{{parquet}}/hospitals.parquet')
  UNION ALL
  SELECT facility_type, facility_id, npi FROM read_parquet('{{parquet}}/facilities.parquet')
)
SELECT e.*, s.facility_id IS NOT NULL AS in_directory, e.npi=s.npi AS selected,
  count(*) OVER (PARTITION BY e.facility_type,e.facility_id)::INTEGER AS observed_npis,
  count(*) OVER (PARTITION BY e.npi)::INTEGER AS observed_facilities
FROM evidence e LEFT JOIN summaries s USING (facility_type,facility_id)
WHERE valid_npi(e.npi) AND e.facility_id IS NOT NULL
