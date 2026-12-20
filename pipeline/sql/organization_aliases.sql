SELECT "NPI"::BIGINT AS npi,
  trim("Provider Other Organization Name") AS alias,
  "Provider Other Organization Name Type Code" AS name_type,
  strptime("Created Date", '%m/%d/%Y')::DATE AS created_date
FROM read_csv('{{raw}}/nppes/othername.csv', header = true, all_varchar = true)
WHERE nullif(trim("Provider Other Organization Name"), '') IS NOT NULL
