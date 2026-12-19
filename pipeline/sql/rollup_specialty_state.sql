-- Dashboard rollup: Medicare activity per specialty × state. Built from the medicare_provider Parquet.
SELECT
  provider_type AS specialty, state, year,
  CAST(count(*) AS INTEGER) AS providers,
  CAST(sum(tot_benes) AS BIGINT) AS benes,
  sum(tot_srvcs) AS services,
  sum(tot_payment) AS payment
FROM read_parquet('{{parquet}}/medicare_provider.parquet')
WHERE provider_type IS NOT NULL AND state IS NOT NULL
GROUP BY 1, 2, 3
