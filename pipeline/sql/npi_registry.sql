SELECT "NPI"::BIGINT AS npi,
  CASE WHEN "Entity Type Code" IN ('1','2') THEN 'active'
    WHEN "Entity Type Code" IS NULL AND "NPI Deactivation Date" IS NOT NULL THEN 'deactivated' END AS status,
  CASE "Entity Type Code" WHEN '1' THEN 'I' WHEN '2' THEN 'O' END AS entity_type,
  strptime("Provider Enumeration Date", '%m/%d/%Y')::DATE AS enumeration_date,
  strptime("NPI Deactivation Date", '%m/%d/%Y')::DATE AS deactivation_date,
  strptime("NPI Reactivation Date", '%m/%d/%Y')::DATE AS reactivation_date
FROM read_csv('{{raw}}/nppes/npidata.csv', header = true, all_varchar = true)
