-- Medicare Durable Medical Equipment, Devices & Supplies, by Referring Provider and Service: what
-- each clinician ordered, per HCPCS code and per rental or purchase. One row per referring NPI,
-- HCPCS code and rental flag. Rows based on fewer than 11 patients are not published by CMS.
SELECT
  CAST("Rfrg_NPI" AS BIGINT) AS npi,
  CAST({{year}} AS SMALLINT) AS year,
  "HCPCS_CD" AS hcpcs_code,
  "Suplr_Rentl_Ind" = 'Y' AS rental,
  nullif(trim("HCPCS_Desc"), '') AS hcpcs_description,
  nullif(trim("RBCS_Lvl"), '') AS category,
  nullif(trim("RBCS_Desc"), '') AS subcategory,
  CASE WHEN length("Rfrg_Prvdr_State_Abrvtn") = 2 THEN "Rfrg_Prvdr_State_Abrvtn" END AS state,
  nullif(trim("Rfrg_Prvdr_Spclty_Desc"), '') AS specialty,
  TRY_CAST("Tot_Suplrs" AS INTEGER) AS tot_suppliers,
  TRY_CAST("Tot_Suplr_Benes" AS INTEGER) AS tot_benes,
  TRY_CAST("Tot_Suplr_Clms" AS INTEGER) AS tot_claims,
  TRY_CAST("Tot_Suplr_Srvcs" AS DOUBLE) AS tot_srvcs,
  TRY_CAST("Avg_Suplr_Sbmtd_Chrg" AS DOUBLE) AS avg_charge,
  TRY_CAST("Avg_Suplr_Mdcr_Alowd_Amt" AS DOUBLE) AS avg_allowed,
  TRY_CAST("Avg_Suplr_Mdcr_Pymt_Amt" AS DOUBLE) AS avg_payment
FROM read_csv('{{raw}}/dme/referrer_services.csv', header = true, all_varchar = true)
