-- Medicare Part D Prescribers, by Provider: prescribing totals per NPI.
SELECT
  CAST("Prscrbr_NPI" AS BIGINT) AS npi,
  CAST({{year}} AS SMALLINT) AS year,
  CASE WHEN length("Prscrbr_State_Abrvtn") = 2 THEN "Prscrbr_State_Abrvtn" END AS state,
  nullif(trim("Prscrbr_Type"), '') AS specialty,
  TRY_CAST("Tot_Clms" AS INTEGER) AS tot_claims,
  TRY_CAST("Tot_30day_Fills" AS DOUBLE) AS tot_30day_fills,
  TRY_CAST("Tot_Drug_Cst" AS DOUBLE) AS tot_drug_cost,
  TRY_CAST("Tot_Day_Suply" AS BIGINT) AS tot_day_supply,
  TRY_CAST("Tot_Benes" AS INTEGER) AS tot_benes,
  TRY_CAST("Brnd_Tot_Clms" AS INTEGER) AS brand_claims,
  TRY_CAST("Brnd_Tot_Drug_Cst" AS DOUBLE) AS brand_cost,
  TRY_CAST("Gnrc_Tot_Clms" AS INTEGER) AS generic_claims,
  TRY_CAST("Gnrc_Tot_Drug_Cst" AS DOUBLE) AS generic_cost,
  TRY_CAST("Opioid_Tot_Clms" AS INTEGER) AS opioid_claims,
  TRY_CAST("Opioid_Prscrbr_Rate" AS DOUBLE) AS opioid_rate
FROM read_csv('{{raw}}/partd_provider.csv', header = true, all_varchar = true)
