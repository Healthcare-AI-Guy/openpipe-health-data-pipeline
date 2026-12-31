-- developer is set when every Lantern listing of the URL names the same one. The directory and Lantern disagree
-- on a trailing slash (.../r4 and .../r4/), so URLs are compared without it; endpoint keeps the directory's spelling.
WITH listings AS (
  SELECT endpoint, developer FROM read_parquet('{{parquet}}/practice_ehr.parquet')
  UNION ALL
  SELECT trim(url), trim(api_developer_name) FROM read_csv('{{raw}}/lantern_ep.csv', all_varchar=true)
  WHERE source='CHPL' AND trim(api_developer_name) NOT IN ('','-')
), developers AS (
  SELECT rtrim(endpoint,'/') AS url, min(developer) AS developer FROM listings
  GROUP BY 1 HAVING count(DISTINCT developer)=1
)
SELECT e.id AS endpoint_id, e.address AS endpoint, split_part(e.address,'/',3) AS host,
  split_part(e.managingOrganization.reference,'/',2) AS organization_id, d.developer
FROM read_json('{{raw}}/npd/03-Endpoint.ndjson.zst', format='newline_delimited', columns={'id': 'VARCHAR', 'status': 'VARCHAR', 'name': 'VARCHAR', 'connectionType': 'STRUCT(code VARCHAR)', 'address': 'VARCHAR', 'managingOrganization': 'STRUCT(reference VARCHAR)'}) e LEFT JOIN developers d ON d.url=rtrim(e.address,'/')
WHERE e.status='active' AND e.connectionType.code='hl7-fhir-rest'
  AND regexp_full_match(e.address,'https://[A-Za-z0-9.-]+(:[0-9]+)?/[^?# ]*')
