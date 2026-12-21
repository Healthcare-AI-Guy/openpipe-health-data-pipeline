SELECT id AS location_id, split_part(managingOrganization.reference, '/', 2) AS organization_id,
  address.line[1] AS address, address.city AS city, address.state AS state, address.country AS country,
  CASE WHEN address.country='US' THEN nullif(regexp_extract(address.postalCode,'^[0-9]{5}'),'') END AS zip5,
  CASE WHEN position.latitude BETWEEN -90 AND 90 THEN position.latitude END AS latitude,
  CASE WHEN position.longitude BETWEEN -180 AND 180 THEN position.longitude END AS longitude
FROM read_json('{{raw}}/npd/02-Location.ndjson.zst', format='newline_delimited', columns={'id': 'VARCHAR', 'status': 'VARCHAR', 'name': 'VARCHAR', 'address': 'STRUCT(city VARCHAR,state VARCHAR,postalCode VARCHAR,country VARCHAR,line VARCHAR[])', 'position': 'STRUCT(latitude DOUBLE,longitude DOUBLE)', 'managingOrganization': 'STRUCT(reference VARCHAR)'})
WHERE status='active'
