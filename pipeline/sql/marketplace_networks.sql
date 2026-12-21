WITH networks AS (
  SELECT p.year, p.state, p.issuer_id, p.network_id, p.issuer_name, p.network_name, p.dental_only,
    count(*)::INTEGER AS plan_count, count(d.plan_id)::INTEGER AS matched_plans
  FROM read_parquet('{{parquet}}/marketplace_plans.parquet') p
  LEFT JOIN (SELECT DISTINCT year, plan_id FROM read_parquet('{{parquet}}/marketplace_providers.parquet')) d USING (year, plan_id)
  GROUP BY ALL
)
SELECT n.*, bool_and(m.optumrx_only) AS optumrx_only, count(m.npi)::INTEGER AS listed_npis,
  count(*) FILTER (WHERE m.registry_status = 'active' AND m.provider_kind = 'individual')::INTEGER AS active_individuals,
  count(*) FILTER (WHERE m.registry_status = 'active' AND m.provider_kind = 'organization')::INTEGER AS active_organizations,
  count(*) FILTER (WHERE m.registry_status = 'active' AND m.provider_kind = 'pharmacy')::INTEGER AS active_pharmacies,
  count(*) FILTER (WHERE m.registry_status = 'active' AND m.provider_kind = 'unknown')::INTEGER AS active_unknown,
  count(*) FILTER (WHERE m.registry_status = 'deactivated')::INTEGER AS deactivated_npis
FROM networks n
LEFT JOIN read_parquet('{{parquet}}/marketplace_network_members.parquet') m USING (year, state, issuer_id, network_id)
GROUP BY ALL
