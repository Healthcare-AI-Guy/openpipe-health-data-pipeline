SELECT "NPI"::BIGINT AS npi, CASE WHEN "Entity Type Code" IN ('1','2') THEN 'active' ELSE 'deactivated' END AS registry_status
FROM read_csv('{{raw}}/npidata_dec.csv', header=true, all_varchar=true)
WHERE "Entity Type Code" IN ('1','2') OR "NPI Deactivation Date" IS NOT NULL
