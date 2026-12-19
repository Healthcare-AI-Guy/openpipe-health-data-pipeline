-- Benchmark rollup: the distribution of Medicare work RVUs per clinician, by Medicare specialty
-- nationally (state = 'US') and by specialty and state. Built from the provider_wrvus Parquet.
-- Individuals with at least some work RVUs only; a cell needs 11 clinicians to be published.
WITH base AS (
  SELECT specialty, state, year, total_wrvus
  FROM read_parquet('{{parquet}}/provider_wrvus.parquet')
  WHERE entity_type = 'I' AND total_wrvus > 0 AND specialty IS NOT NULL
),
cells AS (
  SELECT specialty, 'US' AS state, year, total_wrvus FROM base
  UNION ALL
  SELECT specialty, state, year, total_wrvus FROM base WHERE state IS NOT NULL
)
SELECT
  specialty, state, year,
  CAST(count(*) AS INTEGER) AS providers,
  round(quantile_cont(total_wrvus, 0.25), 1) AS p25,
  round(quantile_cont(total_wrvus, 0.50), 1) AS p50,
  round(quantile_cont(total_wrvus, 0.75), 1) AS p75,
  round(quantile_cont(total_wrvus, 0.90), 1) AS p90,
  round(avg(total_wrvus), 1) AS mean_wrvus,
  round(sum(total_wrvus), 0) AS total_wrvus
FROM cells
GROUP BY 1, 2, 3
HAVING count(*) >= 11
