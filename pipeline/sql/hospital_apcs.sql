-- Medicare Outpatient Hospitals, by Provider and Service: outpatient volume and payment per
-- hospital CCN x comprehensive Ambulatory Payment Classification (APC), calendar year {{year}}.
-- Original Medicare (Part B) only, hospitals paid under the outpatient prospective payment system.
-- CMS publishes only the comprehensive APCs (72 of them: surgical and procedural episodes such as
-- endoscopy, cardiac catheterization, joint replacement, observation stays).
-- Suppression: 45% of the published hospital x APC rows are blank in every figure (fewer than 11
-- beneficiaries). They carry no number, so they are left out. Another 1% give services and
-- payments but hide the beneficiary count; those are kept with beneficiaries NULL.
SELECT
  upper(lpad(trim("Rndrng_Prvdr_CCN"), 6, '0')) AS ccn,
  CAST({{year}} AS SMALLINT) AS year,
  lpad(trim("APC_Cd"), 4, '0') AS apc_code,
  trim("APC_Desc") AS apc_description,
  CAST(TRY_CAST("Bene_Cnt" AS DOUBLE) AS INTEGER) AS beneficiaries,
  CAST(TRY_CAST("CAPC_Srvcs" AS DOUBLE) AS INTEGER) AS services,
  TRY_CAST("Avg_Tot_Sbmtd_Chrgs" AS DOUBLE) AS avg_submitted_charges,
  TRY_CAST("Avg_Mdcr_Alowd_Amt" AS DOUBLE) AS avg_allowed_amount,
  TRY_CAST("Avg_Mdcr_Pymt_Amt" AS DOUBLE) AS avg_medicare_payment,
  CAST(TRY_CAST("Outlier_Srvcs" AS DOUBLE) AS INTEGER) AS outlier_services,
  TRY_CAST("Avg_Mdcr_Outlier_Amt" AS DOUBLE) AS avg_outlier_payment
FROM read_csv('{{raw}}/hfin/outpatient_apc.csv', header = true, all_varchar = true)
WHERE trim("Rndrng_Prvdr_CCN") <> '' AND trim("APC_Cd") <> ''
  AND TRY_CAST("CAPC_Srvcs" AS DOUBLE) IS NOT NULL
