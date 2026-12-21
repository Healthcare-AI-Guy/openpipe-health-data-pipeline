WITH directory AS (
  SELECT try_cast(npi AS BIGINT) AS npi, unnest(plans) AS plan,
    nullif(trim(accepting),'') AS accepting, nullif(try_cast(last_updated_on AS DATE), DATE '1900-01-01') AS updated,
    parse_filename(filename) AS source_file
  FROM read_json(['{{raw}}/qhp/issuer*.json','{{raw}}/kaiser1.json','{{raw}}/hp1.json','{{raw}}/mercy1.json','{{raw}}/net1.json',
    '{{raw}}/orpay1.json','{{raw}}/orpay2.json','{{raw}}/orpay3.json'], format='array', filename=true,
    columns={npi:'VARCHAR', accepting:'VARCHAR', last_updated_on:'VARCHAR',
      plans:'STRUCT(plan_id VARCHAR, plan_id_type VARCHAR, network_tier VARCHAR, years INTEGER[])[]'})
), listings AS (
  SELECT p.year, p.plan_id, d.npi, nullif(trim(plan.network_tier),'') AS tier, accepting, updated, source_file,
    count(*) OVER (PARTITION BY p.year, p.plan_id, d.npi) AS copies
  FROM directory d JOIN read_parquet('{{parquet}}/marketplace_plans.parquet') p ON p.plan_id=plan.plan_id
  WHERE plan.plan_id_type='HIOS-PLAN-ID' AND list_contains(plan.years,p.year) AND valid_npi(d.npi)
)
SELECT year, plan_id, npi, tier AS network_tiers, accepting, updated AS last_updated, source_file AS source_files
FROM listings WHERE copies=1
UNION ALL
SELECT year, plan_id, npi, string_agg(DISTINCT tier, ' | ' ORDER BY tier),
  CASE WHEN min(accepting)=max(accepting) THEN min(accepting) END, max(updated),
  string_agg(DISTINCT source_file, ',' ORDER BY source_file)
FROM listings WHERE copies>1 GROUP BY year, plan_id, npi
