WITH listings AS (
  SELECT *, count(*) OVER (PARTITION BY year, plan_id, npi) AS copies
  FROM read_parquet('{{band}}/*.parquet', hive_partitioning=false)
), combined AS (
SELECT year, plan_id, npi, tier AS network_tiers, accepting, updated AS last_updated, source_file AS source_files
FROM listings WHERE copies=1
UNION ALL
SELECT year, plan_id, npi, string_agg(DISTINCT tier, ' | ' ORDER BY tier),
  CASE WHEN min(accepting)=max(accepting) THEN min(accepting) END, max(updated),
  string_agg(DISTINCT source_file, ',' ORDER BY source_file)
FROM listings WHERE copies>1 GROUP BY year, plan_id, npi
)
SELECT c.*, r.registry_status FROM combined c JOIN directory_npis r USING (npi)
