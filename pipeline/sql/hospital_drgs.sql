-- Medicare Inpatient Hospitals, by Provider and Service: discharges and payments per hospital × MS-DRG.
-- CMS leaves out any hospital × DRG with fewer than 11 discharges, so every row here has 11 or more.
SELECT
  lpad(trim("Rndrng_Prvdr_CCN"), 6, '0') AS ccn,
  CAST({{year}} AS SMALLINT) AS year,
  lpad(trim("DRG_Cd"), 3, '0') AS drg_code,
  trim("DRG_Desc") AS drg_description,
  CAST(TRY_CAST("Tot_Dschrgs" AS DOUBLE) AS INTEGER) AS discharges,
  TRY_CAST("Avg_Submtd_Cvrd_Chrg" AS DOUBLE) AS avg_covered_charges,
  TRY_CAST("Avg_Tot_Pymt_Amt" AS DOUBLE) AS avg_total_payment,
  TRY_CAST("Avg_Mdcr_Pymt_Amt" AS DOUBLE) AS avg_medicare_payment
FROM read_csv('{{raw}}/inpatient_drg.csv', header = true, all_varchar = true)
WHERE trim("Rndrng_Prvdr_CCN") <> '' AND trim("DRG_Cd") <> ''
