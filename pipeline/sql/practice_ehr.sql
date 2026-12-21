WITH listings AS (
  SELECT trim(organization_name) AS organization_name, trim(api_developer_name) AS developer,
    trim(fhir_endpoint_url) AS endpoint, fhir_version,
    regexp_replace(upper(organization_name), '[^A-Z0-9]', '', 'g') AS name_key,
    CASE WHEN NOT contains(address, chr(10)) THEN nullif(regexp_extract(address,
      '([0-9]{5})(?:-?[0-9]{4})?(?:, (?:US|USA))?\s*$',1),'') END AS zip5,
    unnest(string_split(coalesce(identifier_type,''), chr(10))) AS id_type,
    unnest(string_split(coalesce(identifier_value,''), chr(10))) AS identifier
  FROM read_csv('{{raw}}/lantern_org.csv', all_varchar=true, max_line_size=100000000)
  WHERE source='CHPL' AND trim(organization_name) NOT IN ('','-')
    AND trim(api_developer_name) NOT IN ('','-') AND fhir_endpoint_url LIKE 'http%'
), organizations AS (
  SELECT organization_name, developer, endpoint, zip5, name_key, max(fhir_version) AS fhir_version,
    CASE WHEN id_type='NPI' AND valid_npi(try_cast(identifier AS BIGINT)) THEN identifier::BIGINT END AS npi
  FROM listings GROUP BY ALL
), practices AS (
  SELECT regexp_replace(upper(g.name), '[^A-Z0-9]', '', 'g') AS name_key, l.zip5,
    min(g.group_pac_id) AS group_pac_id
  FROM read_parquet('{{parquet}}/groups.parquet') g
  JOIN read_parquet('{{parquet}}/clinician_locations.parquet') l USING (group_pac_id)
  GROUP BY 1,2 HAVING count(DISTINCT g.group_pac_id)=1
)
SELECT md5(to_json([o.organization_name,o.developer,o.endpoint,o.zip5,o.npi::VARCHAR])) AS listing_id,
  o.organization_name, o.developer, o.endpoint, o.fhir_version, o.npi, o.zip5, p.group_pac_id
FROM organizations o LEFT JOIN practices p USING (name_key, zip5)
WHERE length(o.name_key) >= 3
