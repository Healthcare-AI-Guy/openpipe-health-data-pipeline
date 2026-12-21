WITH directory AS (
  SELECT try_cast(npi AS BIGINT) AS npi, unnest(plans) AS plan,
    nullif(trim(accepting),'') AS accepting, try_cast(last_updated_on AS DATE) AS updated, parse_filename(filename) AS source_file
  FROM read_json(['{{raw}}/kaiser1.json','{{raw}}/hp1.json','{{raw}}/mercy1.json','{{raw}}/net1.json',
    '{{raw}}/orpay1.json','{{raw}}/orpay2.json','{{raw}}/orpay3.json'], format='array', filename=true,
    columns={npi:'VARCHAR', accepting:'VARCHAR', last_updated_on:'VARCHAR',
      plans:'STRUCT(plan_id VARCHAR, plan_id_type VARCHAR, network_tier VARCHAR, years INTEGER[])[]'})
)
SELECT p.year, p.plan_id, d.npi, string_agg(DISTINCT nullif(trim(plan.network_tier),''), ' | ' ORDER BY nullif(trim(plan.network_tier),'')) AS network_tiers,
  CASE WHEN count(DISTINCT accepting)=1 THEN min(accepting) END AS accepting, max(updated) AS last_updated,
  string_agg(DISTINCT source_file, ',' ORDER BY source_file) AS source_files
FROM directory d JOIN read_parquet('{{parquet}}/marketplace_plans.parquet') p ON p.plan_id=plan.plan_id
WHERE plan.plan_id_type='HIOS-PLAN-ID' AND list_contains(plan.years,p.year) AND valid_npi(d.npi)
GROUP BY p.year, p.plan_id, d.npi
