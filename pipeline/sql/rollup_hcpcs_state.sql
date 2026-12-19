-- Dashboard rollup: procedure volume per HCPCS code × state. Built from the medicare_service Parquet.
SELECT
  hcpcs_code, state, year,
  CAST(count(DISTINCT npi) AS INTEGER) AS providers,
  CAST(sum(tot_benes) AS BIGINT) AS benes,
  sum(tot_srvcs) AS services,
  sum(avg_payment * tot_srvcs) AS payment
FROM read_parquet('{{parquet}}/medicare_service.parquet')
WHERE state IS NOT NULL
GROUP BY 1, 2, 3
