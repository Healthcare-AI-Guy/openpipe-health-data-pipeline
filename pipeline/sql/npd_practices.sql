WITH roles AS (
  SELECT id AS role_id, split_part(practitioner.reference,'/',2)::BIGINT AS npi,
    split_part(organization.reference,'/',2) AS organization_id, location,
    list_filter(extension[1].extension, lambda e: e.url='acceptingPatients')[1].valueCodeableConcept.coding[1].code AS accepting_code
  FROM read_json('{{raw}}/npd/07-PractitionerRole.ndjson.zst', format='newline_delimited', columns={'id': 'VARCHAR', 'active': 'BOOLEAN', 'practitioner': 'STRUCT(reference VARCHAR)', 'organization': 'STRUCT(reference VARCHAR)', 'location': 'STRUCT(reference VARCHAR)[]', 'endpoint': 'STRUCT(reference VARCHAR)[]', 'extension': 'STRUCT(url VARCHAR,extension STRUCT(url VARCHAR,valueCodeableConcept STRUCT(coding STRUCT(code VARCHAR)[]))[])[]', 'healthcareService': 'STRUCT(reference VARCHAR)[]'})
  WHERE active AND organization IS NOT NULL AND valid_npi(try_cast(split_part(practitioner.reference,'/',2) AS BIGINT))
), verified AS (
  SELECT npi, entity_type FROM read_parquet('{{parquet}}/npd_providers.parquet') WHERE entity_type=registry_type
)
SELECT role_id, r.npi, i.entity_type, organization_id, accepting_code, unnest(range(1,greatest(1,len(location))+1))::INTEGER AS location_number,
  split_part(unnest(location).reference,'/',2) AS location_id
FROM roles r
JOIN verified i ON i.npi=r.npi AND i.entity_type='I'
JOIN verified o ON o.npi=try_cast(r.organization_id AS BIGINT) AND o.entity_type='O'
