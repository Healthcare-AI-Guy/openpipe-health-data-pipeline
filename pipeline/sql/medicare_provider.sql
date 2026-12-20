-- Medicare Physician & Other Practitioners, by Provider. Blank cells are CMS small-cell suppression (<11 patients).
SELECT
  CAST("Rndrng_NPI" AS BIGINT) AS npi,
  CAST({{year}} AS SMALLINT) AS year,
  nullif(trim("Rndrng_Prvdr_Last_Org_Name"), '') AS last_org_name,
  nullif(trim("Rndrng_Prvdr_First_Name"), '') AS first_name,
  nullif(trim("Rndrng_Prvdr_Crdntls"), '') AS credentials,
  nullif("Rndrng_Prvdr_Ent_Cd", '') AS entity_type,
  nullif(trim("Rndrng_Prvdr_City"), '') AS city,
  CASE WHEN length("Rndrng_Prvdr_State_Abrvtn") = 2 THEN "Rndrng_Prvdr_State_Abrvtn" END AS state,
  CASE WHEN "Rndrng_Prvdr_Cntry" = 'US' AND regexp_full_match("Rndrng_Prvdr_Zip5", '[0-9]{5}') THEN "Rndrng_Prvdr_Zip5" END AS zip5,
  nullif(trim("Rndrng_Prvdr_Type"), '') AS provider_type,
  TRY_CAST("Tot_HCPCS_Cds" AS INTEGER) AS tot_hcpcs_codes,
  TRY_CAST("Tot_Benes" AS INTEGER) AS tot_benes,
  TRY_CAST("Tot_Srvcs" AS DOUBLE) AS tot_srvcs,
  TRY_CAST("Tot_Sbmtd_Chrg" AS DOUBLE) AS tot_charges,
  TRY_CAST("Tot_Mdcr_Alowd_Amt" AS DOUBLE) AS tot_allowed,
  TRY_CAST("Tot_Mdcr_Pymt_Amt" AS DOUBLE) AS tot_payment,
  TRY_CAST("Drug_Mdcr_Pymt_Amt" AS DOUBLE) AS drug_tot_payment,
  TRY_CAST("Med_Mdcr_Pymt_Amt" AS DOUBLE) AS med_tot_payment,
  TRY_CAST("Bene_Avg_Age" AS DOUBLE) AS avg_age,
  TRY_CAST("Bene_Dual_Cnt" AS INTEGER) AS dual_benes,
  TRY_CAST("Bene_Avg_Risk_Scre" AS DOUBLE) AS avg_risk_score
FROM read_csv('{{raw}}/medicare_provider.csv', header = true, all_varchar = true)
