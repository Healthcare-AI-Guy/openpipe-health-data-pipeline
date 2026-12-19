-- Procedure code dictionary, derived from the codes that actually appear in the service file.
SELECT
  "HCPCS_Cd" AS code,
  any_value("HCPCS_Desc") AS description,
  bool_or("HCPCS_Drug_Ind" = 'Y') AS is_drug,
  CAST(count(DISTINCT "Rndrng_NPI") AS INTEGER) AS providers,
  sum(TRY_CAST("Tot_Srvcs" AS DOUBLE)) AS tot_srvcs
FROM read_csv('{{raw}}/medicare_service.csv', header = true, all_varchar = true)
GROUP BY 1
