WITH people AS (
  SELECT id::BIGINT AS npi, 'I' AS entity_type,
    list_transform(name, lambda n: nullif(trim(concat_ws(' ', n.given[1], n.family)), '')) AS names,
    list_filter(extension, lambda e: ends_with(e.url,'/base-ext-cms-identity-verified'))[1].valueBoolean AS identity_verified,
    list_filter(extension, lambda e: ends_with(e.url,'/base-ext-cms_medicare_enrollment'))[1].valueBoolean AS medicare_enrolled
  FROM read_json('{{raw}}/npd/06-Practitioner.ndjson.zst', format='newline_delimited', columns={'id': 'VARCHAR', 'active': 'BOOLEAN', 'identifier': 'STRUCT(system VARCHAR,value VARCHAR)[]', 'extension': 'STRUCT(url VARCHAR,valueBoolean BOOLEAN)[]', 'name': 'STRUCT(family VARCHAR,given VARCHAR[])[]'})
  WHERE active AND valid_npi(try_cast(id AS BIGINT)) AND identifier[1].value=id AND ends_with(identifier[1].system,'/npi')
  UNION ALL
  SELECT npi, 'O', [name], NULL, NULL FROM read_parquet('{{parquet}}/npd_organizations.parquet') WHERE npi IS NOT NULL
), registry AS (
  SELECT "NPI"::BIGINT AS npi, CASE "Entity Type Code" WHEN '1' THEN 'I' WHEN '2' THEN 'O' END AS entity_type,
    nullif(trim(CASE WHEN "Entity Type Code"='1' THEN concat_ws(' ', "Provider First Name", "Provider Last Name (Legal Name)")
      ELSE "Provider Organization Name (Legal Business Name)" END),'') AS name,
    nullif(trim("Provider Other Organization Name"),'') AS other_name
  FROM read_csv('{{raw}}/npidata_dec.csv', header=true, all_varchar=true)
)
SELECT d.npi, d.entity_type, CASE WHEN d.entity_type='O' THEN d.npi::VARCHAR END AS organization_id,
  d.names[1] AS directory_name, d.identity_verified, d.medicare_enrolled,
  r.entity_type AS registry_type, r.name AS registry_name,
  CASE WHEN r.npi IS NULL THEN 'absent' WHEN r.entity_type IS NULL THEN 'deactivated'
    WHEN d.entity_type<>r.entity_type THEN 'type_conflict'
    WHEN d.names[1] IS NULL OR r.name IS NULL THEN 'name_unknown'
    WHEN list_contains(list_transform(d.names, lambda n: upper(trim(n))),upper(r.name)) THEN 'match'
    WHEN upper(d.names[1])=upper(r.other_name) THEN 'alternate_name'
    WHEN regexp_replace(upper(d.names[1]),'[^0-9A-Z]','','g')=regexp_replace(upper(r.name),'[^0-9A-Z]','','g')
      AND regexp_matches(r.name,'[0-9A-Za-z]') THEN 'format_only'
    ELSE 'name_difference' END AS registry_comparison
FROM people d LEFT JOIN registry r USING(npi)
