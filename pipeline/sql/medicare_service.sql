-- Medicare Physician & Other Practitioners, by Provider and Service: volume per NPI × HCPCS × place of service.
SELECT
  CAST("Rndrng_NPI" AS BIGINT) AS npi,
  CAST({{year}} AS SMALLINT) AS year,
  "HCPCS_Cd" AS hcpcs_code,
  "Place_Of_Srvc" AS place_of_service,
  CASE WHEN length("Rndrng_Prvdr_State_Abrvtn") = 2 THEN "Rndrng_Prvdr_State_Abrvtn" END AS state,
  nullif(trim("Rndrng_Prvdr_Type"), '') AS specialty,
  TRY_CAST("Tot_Benes" AS INTEGER) AS tot_benes,
  TRY_CAST("Tot_Srvcs" AS DOUBLE) AS tot_srvcs,
  TRY_CAST("Tot_Bene_Day_Srvcs" AS INTEGER) AS tot_bene_day_srvcs,
  TRY_CAST("Avg_Sbmtd_Chrg" AS DOUBLE) AS avg_charge,
  TRY_CAST("Avg_Mdcr_Alowd_Amt" AS DOUBLE) AS avg_allowed,
  TRY_CAST("Avg_Mdcr_Pymt_Amt" AS DOUBLE) AS avg_payment
FROM read_csv('{{raw}}/medicare_service.csv', header = true, all_varchar = true)
