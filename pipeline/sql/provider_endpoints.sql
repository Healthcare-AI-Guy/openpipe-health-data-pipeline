WITH endpoints AS (
  SELECT "NPI"::BIGINT AS npi, "Endpoint Type" AS endpoint_type, trim("Endpoint") AS endpoint,
    nullif(trim("Endpoint Description"), '') AS description,
    "Affiliation" = 'Y' AS affiliated, nullif(trim("Affiliation Legal Business Name"), '') AS affiliation_name,
    "Use Code" AS use_code, nullif(trim("Use Description"), '') AS use_description,
    nullif(trim("Other Use Description"), '') AS other_use,
    "Content Type" AS content_type, nullif(trim("Content Description"), '') AS content_description,
    nullif(trim("Other Content Description"), '') AS other_content,
    nullif(trim("Affiliation Address Line One"), '') AS address1, nullif(trim("Affiliation Address Line Two"), '') AS address2,
    nullif(trim("Affiliation Address City"), '') AS city, nullif(trim("Affiliation Address State"), '') AS region,
    "Affiliation Address Country" AS country_code, nullif(trim("Affiliation Address Postal Code"), '') AS postal_code,
    count(*)::INTEGER AS source_rows
  FROM read_csv('{{raw}}/nppes/endpoint.csv', header = true, all_varchar = true)
  WHERE nullif(trim("Endpoint"), '') IS NOT NULL
  GROUP BY ALL
)
SELECT e.*, CASE WHEN endpoint_type = 'DIRECT'
    THEN regexp_full_match(endpoint, '[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+')
    ELSE regexp_full_match(endpoint, 'https?://[^/[:space:]]+[^[:space:]]*', 'i') END AS format_matches,
  row_number() OVER (PARTITION BY npi ORDER BY e)::INTEGER AS endpoint_id
FROM endpoints e
