WITH links AS (
  SELECT split_part(practitioner.reference,'/',2) AS provider_id, 'I' AS kind, split_part(unnest(endpoint).reference,'/',2) AS endpoint_id
  FROM read_json('{{raw}}/npd/07-PractitionerRole.ndjson.zst', format='newline_delimited', columns={'id': 'VARCHAR', 'active': 'BOOLEAN', 'practitioner': 'STRUCT(reference VARCHAR)', 'organization': 'STRUCT(reference VARCHAR)', 'location': 'STRUCT(reference VARCHAR)[]', 'endpoint': 'STRUCT(reference VARCHAR)[]', 'extension': 'STRUCT(url VARCHAR,valueReference STRUCT(reference VARCHAR))[]', 'healthcareService': 'STRUCT(reference VARCHAR)[]'}) WHERE active AND endpoint IS NOT NULL
  UNION ALL
  SELECT id, 'O', split_part(unnest(endpoint).reference,'/',2)
  FROM read_json('{{raw}}/npd/01-Organization.ndjson.zst', format='newline_delimited', columns={'id': 'VARCHAR', 'active': 'BOOLEAN', 'name': 'VARCHAR', 'identifier': 'STRUCT(system VARCHAR,value VARCHAR)[]', 'type': 'STRUCT(text VARCHAR)[]', 'partOf': 'STRUCT(reference VARCHAR)', 'endpoint': 'STRUCT(reference VARCHAR)[]'}) WHERE active AND type[1].text='Healthcare Provider' AND endpoint IS NOT NULL
)
SELECT DISTINCT p.npi, p.entity_type, l.endpoint_id
FROM links l JOIN read_parquet('{{parquet}}/npd_fhir_endpoints.parquet') e USING(endpoint_id)
JOIN read_parquet('{{parquet}}/npd_providers.parquet') p ON p.npi=try_cast(l.provider_id AS BIGINT) AND p.entity_type=l.kind AND p.registry_type=l.kind
