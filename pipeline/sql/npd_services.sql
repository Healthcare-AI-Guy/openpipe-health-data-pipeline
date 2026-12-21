SELECT id AS service_id, split_part(providedBy.reference,'/',2) AS organization_id,
  nullif(trim(name),'') AS name,
  nullif(array_to_string(list_distinct(list_transform(specialty, lambda s: s.text)), ' | '),'') AS specialties
FROM read_json('{{raw}}/npd/04-HealthcareService.ndjson.zst', format='newline_delimited', columns={'id': 'VARCHAR', 'active': 'BOOLEAN', 'location': 'STRUCT(reference VARCHAR)[]', 'extension': 'STRUCT(url VARCHAR,valueReference STRUCT(reference VARCHAR))[]', 'specialty': 'STRUCT(text VARCHAR)[]', 'name': 'VARCHAR', 'providedBy': 'STRUCT(reference VARCHAR)'}) WHERE active
