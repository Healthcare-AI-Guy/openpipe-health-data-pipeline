WITH source AS (
  SELECT try_cast(billing_provider_npi_num AS BIGINT) AS npi,
    HCPCS_CODE AS hcpcs_code, claim_from_month, total_claim_lines, total_paid
  FROM read_parquet('{{raw}}/medicaid.parquet')
  WHERE servicing_provider_npi_num IS NULL OR valid_npi(try_cast(servicing_provider_npi_num AS BIGINT))
)
SELECT npi, hcpcs_code, left(claim_from_month, 4)::SMALLINT AS year,
  bit_count(bit_or(1 << (right(claim_from_month, 2)::INT - 1)))::SMALLINT AS reported_months,
  sum(total_claim_lines)::BIGINT AS claim_lines, sum(total_paid::DECIMAL(18,2))::DOUBLE AS paid
FROM source
WHERE valid_npi(npi) AND regexp_full_match(hcpcs_code, '[0-9A-Z]{5}')
GROUP BY npi, hcpcs_code, year
