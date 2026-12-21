WITH links AS (
  SELECT split_part(extension[1].valueReference.reference,'/',2) AS network_id,
    split_part(practitioner.reference,'/',2) AS provider_id, 'I' AS entity_type
  FROM read_json('{{raw}}/npd/07-PractitionerRole.ndjson.zst', format='newline_delimited', columns={'id': 'VARCHAR', 'active': 'BOOLEAN', 'practitioner': 'STRUCT(reference VARCHAR)', 'organization': 'STRUCT(reference VARCHAR)', 'location': 'STRUCT(reference VARCHAR)[]', 'endpoint': 'STRUCT(reference VARCHAR)[]', 'extension': 'STRUCT(url VARCHAR,valueReference STRUCT(reference VARCHAR))[]', 'healthcareService': 'STRUCT(reference VARCHAR)[]'})
  WHERE active AND ends_with(extension[1].url,'/base-ext-network-reference') AND starts_with(extension[1].valueReference.reference,'Organization/')
  UNION ALL
  SELECT split_part(unnest(network).reference,'/',2), split_part(participatingOrganization.reference,'/',2), 'O'
  FROM read_json('{{raw}}/npd/08-OrganizationAffiliation.ndjson.zst', format='newline_delimited', columns={'id': 'VARCHAR', 'active': 'BOOLEAN', 'organization': 'STRUCT(reference VARCHAR)', 'participatingOrganization': 'STRUCT(reference VARCHAR)', 'network': 'STRUCT(reference VARCHAR)[]', 'healthcareService': 'STRUCT(reference VARCHAR)[]', 'code': 'STRUCT(text VARCHAR)[]', 'location': 'STRUCT(reference VARCHAR)[]'})
  WHERE active AND network IS NOT NULL
)
SELECT l.network_id, p.npi, p.entity_type FROM links l
JOIN read_parquet('{{parquet}}/npd_providers.parquet') p ON p.npi=try_cast(l.provider_id AS BIGINT)
  AND l.entity_type=p.entity_type AND p.entity_type=p.registry_type
