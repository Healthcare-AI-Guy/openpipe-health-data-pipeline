-- Medicare Durable Medical Equipment, Devices & Supplies, by Referring Provider: what each clinician
-- ordered for Medicare patients across every supplier that filled the orders. One row per referring NPI.
-- CMS blanks counts under 11 patients (and the figures that would reveal them); they become NULL.
SELECT
  CAST("Rfrg_NPI" AS BIGINT) AS npi,
  CAST({{year}} AS SMALLINT) AS year,
  nullif(trim("Rfrg_Prvdr_Last_Name_Org"), '') AS last_org_name,
  nullif(trim("Rfrg_Prvdr_First_Name"), '') AS first_name,
  nullif(trim("Rfrg_Prvdr_Crdntls"), '') AS credentials,
  nullif(trim("Rfrg_Prvdr_Ent_Cd"), '') AS entity_type,
  nullif(trim("Rfrg_Prvdr_City"), '') AS city,
  CASE WHEN length("Rfrg_Prvdr_State_Abrvtn") = 2 THEN "Rfrg_Prvdr_State_Abrvtn" END AS state,
  CASE WHEN "Rfrg_Prvdr_Cntry" = 'US' AND regexp_full_match("Rfrg_Prvdr_Zip5", '[0-9]{5}') THEN "Rfrg_Prvdr_Zip5" END AS zip5,
  nullif(trim("Rfrg_Prvdr_Spclty_Desc"), '') AS specialty,
  TRY_CAST("Tot_Suplrs" AS INTEGER) AS tot_suppliers,
  TRY_CAST("Tot_Suplr_HCPCS_Cds" AS INTEGER) AS tot_hcpcs_codes,
  TRY_CAST("Tot_Suplr_Benes" AS INTEGER) AS tot_benes,
  TRY_CAST("Tot_Suplr_Clms" AS INTEGER) AS tot_claims,
  TRY_CAST("Tot_Suplr_Srvcs" AS DOUBLE) AS tot_srvcs,
  TRY_CAST("Suplr_Sbmtd_Chrgs" AS DOUBLE) AS tot_charges,
  TRY_CAST("Suplr_Mdcr_Alowd_Amt" AS DOUBLE) AS tot_allowed,
  TRY_CAST("Suplr_Mdcr_Pymt_Amt" AS DOUBLE) AS tot_payment,
  TRY_CAST("DME_Tot_Suplr_Clms" AS INTEGER) AS dme_claims,
  TRY_CAST("DME_Suplr_Mdcr_Pymt_Amt" AS DOUBLE) AS dme_payment,
  TRY_CAST("POS_Tot_Suplr_Clms" AS INTEGER) AS pos_claims,
  TRY_CAST("POS_Suplr_Mdcr_Pymt_Amt" AS DOUBLE) AS pos_payment,
  TRY_CAST("Drug_Tot_Suplr_Clms" AS INTEGER) AS drug_claims,
  TRY_CAST("Drug_Suplr_Mdcr_Pymt_Amt" AS DOUBLE) AS drug_payment,
  TRY_CAST("Bene_Avg_Age" AS DOUBLE) AS avg_age,
  TRY_CAST("Bene_Avg_Risk_Scre" AS DOUBLE) AS avg_risk_score
FROM read_csv('{{raw}}/dme/referrers.csv', header = true, all_varchar = true)
