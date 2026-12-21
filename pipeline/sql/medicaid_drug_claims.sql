WITH cells AS (
  SELECT try_cast(billing_provider_npi_num AS BIGINT) AS billing_npi,
    try_cast(prescribing_provider_npi_num AS BIGINT) AS prescriber_npi,
    national_drug_code AS ndc, left(claim_from_month, 4)::SMALLINT AS year,
    right(claim_from_month, 2)::INT AS month, total_claim_lines, total_paid
  FROM read_parquet('{{raw}}/medicaid_ndc.parquet')
  WHERE regexp_full_match(national_drug_code, '[0-9]{11}')
    AND national_drug_code <> repeat(left(national_drug_code, 1), 11)
    AND (billing_provider_npi_num IS NULL OR valid_npi(try_cast(billing_provider_npi_num AS BIGINT)))
    AND (prescribing_provider_npi_num IS NULL OR valid_npi(try_cast(prescribing_provider_npi_num AS BIGINT)))
)
SELECT md5(to_json([billing_npi::VARCHAR, prescriber_npi::VARCHAR, ndc, year::VARCHAR])) AS claim_group_id,
  billing_npi, prescriber_npi, ndc, year, bit_count(bit_or(1 << (month-1)))::SMALLINT AS reported_months,
  sum(total_claim_lines)::BIGINT AS claim_lines, sum(total_paid::DECIMAL(18,2))::DOUBLE AS paid
FROM cells WHERE billing_npi IS NOT NULL OR prescriber_npi IS NOT NULL
GROUP BY billing_npi, prescriber_npi, ndc, year
