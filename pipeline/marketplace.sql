WITH directory AS (
  SELECT try_cast(npi AS BIGINT) AS npi, unnest(plans) AS plan,
    nullif(trim(accepting),'') AS accepting, try_cast(last_updated_on AS DATE) AS reported,
    regexp_replace(parse_filename(filename),'\.zst$','') AS source_file
  FROM read_json([{{raw_files}}], format='array', filename=true,
    columns={npi:'VARCHAR', accepting:'VARCHAR', last_updated_on:'VARCHAR',
      plans:'STRUCT(plan_id VARCHAR, plan_id_type VARCHAR, network_tier VARCHAR, years INTEGER[])[]'})
)
SELECT p.year, p.plan_id, d.npi, nullif(nullif(trim(plan.network_tier),''),'NULL') AS tier, accepting,
  CASE WHEN reported BETWEEN DATE '2005-05-23' AND current_date THEN reported END AS updated, source_file,
  d.npi // 10000000 AS band
FROM directory d JOIN read_parquet('{{parquet}}/marketplace_plans.parquet') p ON p.plan_id=plan.plan_id
WHERE plan.plan_id_type='HIOS-PLAN-ID' AND list_contains(plan.years,p.year) AND valid_npi(d.npi)
