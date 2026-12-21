WITH plans AS (
  SELECT year, plan_id, state, issuer_id, network_id, dental_only,
    dense_rank() OVER (ORDER BY year, state, issuer_id, network_id)::INTEGER AS network_key
  FROM read_parquet('{{parquet}}/marketplace_plans.parquet')
), memberships AS (
  SELECT network_key, npi, count(*)::INTEGER AS listed_plans,
    max(last_updated) AS last_updated, min(registry_status) AS registry_status,
    bool_and(source_files = 'issuer012_02.json') AS optumrx_only
  FROM read_parquet('{{parquet}}/marketplace_providers.parquet')
  JOIN plans USING (year, plan_id)
  GROUP BY network_key, npi
)
SELECT p.year, p.state, p.issuer_id, p.network_id, m.npi, m.listed_plans, p.dental_only,
  m.last_updated, m.registry_status, m.optumrx_only,
  CASE WHEN r.specialty = 'Pharmacy' THEN 'pharmacy'
       WHEN r.entity_type = 'I' THEN 'individual'
       WHEN r.entity_type = 'O' THEN 'organization'
       ELSE 'unknown' END AS provider_kind,
  r.state AS practice_state, r.specialty
FROM memberships m
JOIN (SELECT DISTINCT network_key, year, state, issuer_id, network_id, dental_only FROM plans) p USING (network_key)
LEFT JOIN read_parquet('{{parquet}}/providers.parquet') r USING (npi)
