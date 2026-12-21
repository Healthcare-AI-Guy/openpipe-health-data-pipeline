SELECT id AS organization_id, nullif(trim(name),'') AS name, type[1].text AS organization_type,
  CASE WHEN type[1].text='Healthcare Provider' AND valid_npi(try_cast(id AS BIGINT))
    AND list_contains(list_transform(list_filter(identifier, lambda i: ends_with(i.system,'/npi')), lambda i: i.value), id)
    THEN id::BIGINT END AS npi,
  nullif(split_part(partOf.reference, '/', 2),'') AS parent_organization_id
FROM read_json('{{raw}}/npd/01-Organization.ndjson.zst', format='newline_delimited', columns={'id': 'VARCHAR', 'active': 'BOOLEAN', 'name': 'VARCHAR', 'identifier': 'STRUCT(system VARCHAR,value VARCHAR)[]', 'type': 'STRUCT(text VARCHAR)[]', 'partOf': 'STRUCT(reference VARCHAR)', 'endpoint': 'STRUCT(reference VARCHAR)[]'})
WHERE active
