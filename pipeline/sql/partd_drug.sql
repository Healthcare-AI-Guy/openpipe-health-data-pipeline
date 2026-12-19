-- Medicare Part D Prescribers, by Provider and Drug: prescribing volume per NPI × drug.
SELECT
  CAST("Prscrbr_NPI" AS BIGINT) AS npi,
  CAST({{year}} AS SMALLINT) AS year,
  trim("Brnd_Name") AS brand_name,
  trim("Gnrc_Name") AS generic_name,
  any_value(CASE WHEN length("Prscrbr_State_Abrvtn") = 2 THEN "Prscrbr_State_Abrvtn" END) AS state,
  any_value(nullif(trim("Prscrbr_Type"), '')) AS specialty,
  CAST(sum(TRY_CAST("Tot_Clms" AS INTEGER)) AS INTEGER) AS tot_claims,
  sum(TRY_CAST("Tot_30day_Fills" AS DOUBLE)) AS tot_30day_fills,
  CAST(sum(TRY_CAST("Tot_Day_Suply" AS INTEGER)) AS INTEGER) AS tot_day_supply,
  sum(TRY_CAST("Tot_Drug_Cst" AS DOUBLE)) AS tot_drug_cost,
  CAST(sum(TRY_CAST("Tot_Benes" AS INTEGER)) AS INTEGER) AS tot_benes
FROM read_csv('{{raw}}/partd_drug.csv', header = true, all_varchar = true)
GROUP BY 1, 2, 3, 4
