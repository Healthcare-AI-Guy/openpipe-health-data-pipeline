SELECT "ENROLLMENT ID" AS enrollment_id, "ASSOCIATE ID" AS pac_id,
  CASE parse_filename(filename)
    WHEN 'hospital_enrollments.csv' THEN 'hospital' WHEN 'snf_enrollments.csv' THEN 'nursing_home'
    WHEN 'hha_enrollments.csv' THEN 'home_health_agency' WHEN 'hospice_enrollments.csv' THEN 'hospice'
    WHEN 'fqhc_enrollments.csv' THEN 'fqhc' WHEN 'rhc_enrollments.csv' THEN 'rural_health_clinic'
  END AS facility_type,
  trim("CCN") AS facility_id, "NPI"::BIGINT AS npi, "MULTIPLE NPI FLAG"='Y' AS multiple_flag,
  "ORGANIZATION NAME" AS name, "DOING BUSINESS AS NAME" AS dba, "ADDRESS LINE 1" AS address,
  "ADDRESS LINE 2" AS address2, "CITY" AS city, "STATE" AS state, "ZIP CODE" AS postal_code
FROM (
  SELECT * FROM read_csv(['{{raw}}/hospital_enrollments.csv','{{raw}}/fac/snf_enrollments.csv'], header=true, all_varchar=true, filename=true, union_by_name=true)
  UNION ALL BY NAME
  SELECT * FROM read_csv(['{{raw}}/fac/hha_enrollments.csv','{{raw}}/fac/hospice_enrollments.csv','{{raw}}/fac/fqhc_enrollments.csv','{{raw}}/fac/rhc_enrollments.csv'],
    header=true, all_varchar=true, filename=true, union_by_name=true, encoding='windows-1252')
)
