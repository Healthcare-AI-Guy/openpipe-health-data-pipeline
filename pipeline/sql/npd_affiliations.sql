SELECT DISTINCT p.npi, p.entity_type,
  split_part(organization.reference,'/',2) AS organization_id
FROM read_json('{{raw}}/npd/08-OrganizationAffiliation.ndjson.zst', format='newline_delimited', columns={'id': 'VARCHAR', 'active': 'BOOLEAN', 'organization': 'STRUCT(reference VARCHAR)', 'participatingOrganization': 'STRUCT(reference VARCHAR)', 'network': 'STRUCT(reference VARCHAR)[]', 'healthcareService': 'STRUCT(reference VARCHAR)[]', 'code': 'STRUCT(text VARCHAR)[]', 'location': 'STRUCT(reference VARCHAR)[]'})
JOIN read_parquet('{{parquet}}/npd_providers.parquet') p ON p.npi=try_cast(split_part(participatingOrganization.reference,'/',2) AS BIGINT)
WHERE p.registry_type='O' AND p.entity_type='O' AND active AND code[1].text='Member Of'
