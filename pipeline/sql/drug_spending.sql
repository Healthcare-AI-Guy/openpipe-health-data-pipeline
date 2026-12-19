-- CMS Drug Spending dashboards: national spending per drug and year for Medicare Part D, Medicare Part B and
-- Medicaid, reshaped from one column per year to one row per year.
--   Part D and Medicaid list each drug once per manufacturer AND once as manufacturer = 'Overall' (all manufacturers).
--   Use the 'Overall' rows for a drug's total, or the sum would double. Part B has no manufacturer: every row is 'Overall'.
--   Part B is per HCPCS code; CMS marks some Part B names with a trailing asterisk (a source footnote), removed here.
-- A drug with no spending in a year has no row for that year. Spending is gross: before manufacturer rebates.
WITH partd AS (
  SELECT 'part_d' AS program, trim("Brnd_Name") AS brand_name, trim("Gnrc_Name") AS generic_name, trim("Mftr_Name") AS manufacturer,
    TRY_CAST("Tot_Mftr" AS INTEGER) AS manufacturers, NULL AS hcpcs_code, CAST(year AS SMALLINT) AS year,
    TRY_CAST(spending AS DOUBLE) AS total_spending, TRY_CAST(units AS DOUBLE) AS dosage_units, TRY_CAST(claims AS DOUBLE) AS claims,
    TRY_CAST(benes AS DOUBLE) AS benes, TRY_CAST(per_unit AS DOUBLE) AS avg_spend_per_unit, TRY_CAST(per_claim AS DOUBLE) AS avg_spend_per_claim,
    TRY_CAST(per_bene AS DOUBLE) AS avg_spend_per_bene, outlier = '1' AS outlier,
    TRY_CAST("Chg_Avg_Spnd_Per_Dsg_Unt_23_24" AS DOUBLE) AS unit_price_change_1y, TRY_CAST("CAGR_Avg_Spnd_Per_Dsg_Unt_20_24" AS DOUBLE) AS unit_price_cagr
  FROM read_csv('{{raw}}/partd_spending.csv', header = true, all_varchar = true) UNPIVOT INCLUDE NULLS ((spending, units, claims, benes, per_unit, per_claim, per_bene, outlier) FOR year IN (
    ("Tot_Spndng_2020", "Tot_Dsg_Unts_2020", "Tot_Clms_2020", "Tot_Benes_2020", "Avg_Spnd_Per_Dsg_Unt_Wghtd_2020", "Avg_Spnd_Per_Clm_2020", "Avg_Spnd_Per_Bene_2020", "Outlier_Flag_2020") AS "2020",
    ("Tot_Spndng_2021", "Tot_Dsg_Unts_2021", "Tot_Clms_2021", "Tot_Benes_2021", "Avg_Spnd_Per_Dsg_Unt_Wghtd_2021", "Avg_Spnd_Per_Clm_2021", "Avg_Spnd_Per_Bene_2021", "Outlier_Flag_2021") AS "2021",
    ("Tot_Spndng_2022", "Tot_Dsg_Unts_2022", "Tot_Clms_2022", "Tot_Benes_2022", "Avg_Spnd_Per_Dsg_Unt_Wghtd_2022", "Avg_Spnd_Per_Clm_2022", "Avg_Spnd_Per_Bene_2022", "Outlier_Flag_2022") AS "2022",
    ("Tot_Spndng_2023", "Tot_Dsg_Unts_2023", "Tot_Clms_2023", "Tot_Benes_2023", "Avg_Spnd_Per_Dsg_Unt_Wghtd_2023", "Avg_Spnd_Per_Clm_2023", "Avg_Spnd_Per_Bene_2023", "Outlier_Flag_2023") AS "2023",
    ("Tot_Spndng_2024", "Tot_Dsg_Unts_2024", "Tot_Clms_2024", "Tot_Benes_2024", "Avg_Spnd_Per_Dsg_Unt_Wghtd_2024", "Avg_Spnd_Per_Clm_2024", "Avg_Spnd_Per_Bene_2024", "Outlier_Flag_2024") AS "2024"
  ))
),
medicaid AS (
  SELECT 'medicaid' AS program, trim("Brnd_Name") AS brand_name, trim("Gnrc_Name") AS generic_name, trim("Mftr_Name") AS manufacturer,
    TRY_CAST("Tot_Mftr" AS INTEGER) AS manufacturers, NULL AS hcpcs_code, CAST(year AS SMALLINT) AS year,
    TRY_CAST(spending AS DOUBLE) AS total_spending, TRY_CAST(units AS DOUBLE) AS dosage_units, TRY_CAST(claims AS DOUBLE) AS claims,
    CAST(NULL AS DOUBLE) AS benes, TRY_CAST(per_unit AS DOUBLE) AS avg_spend_per_unit, TRY_CAST(per_claim AS DOUBLE) AS avg_spend_per_claim,
    CAST(NULL AS DOUBLE) AS avg_spend_per_bene, outlier = '1' AS outlier,
    TRY_CAST("Chg_Avg_Spnd_Per_Dsg_Unt_23_24" AS DOUBLE) AS unit_price_change_1y, TRY_CAST("CAGR_Avg_Spnd_Per_Dsg_Unt_20_24" AS DOUBLE) AS unit_price_cagr
  FROM read_csv('{{raw}}/medicaid_spending.csv', header = true, all_varchar = true) UNPIVOT INCLUDE NULLS ((spending, units, claims, per_unit, per_claim, outlier) FOR year IN (
    ("Tot_Spndng_2020", "Tot_Dsg_Unts_2020", "Tot_Clms_2020", "Avg_Spnd_Per_Dsg_Unt_Wghtd_2020", "Avg_Spnd_Per_Clm_2020", "Outlier_Flag_2020") AS "2020",
    ("Tot_Spndng_2021", "Tot_Dsg_Unts_2021", "Tot_Clms_2021", "Avg_Spnd_Per_Dsg_Unt_Wghtd_2021", "Avg_Spnd_Per_Clm_2021", "Outlier_Flag_2021") AS "2021",
    ("Tot_Spndng_2022", "Tot_Dsg_Unts_2022", "Tot_Clms_2022", "Avg_Spnd_Per_Dsg_Unt_Wghtd_2022", "Avg_Spnd_Per_Clm_2022", "Outlier_Flag_2022") AS "2022",
    ("Tot_Spndng_2023", "Tot_Dsg_Unts_2023", "Tot_Clms_2023", "Avg_Spnd_Per_Dsg_Unt_Wghtd_2023", "Avg_Spnd_Per_Clm_2023", "Outlier_Flag_2023") AS "2023",
    ("Tot_Spndng_2024", "Tot_Dsg_Unts_2024", "Tot_Clms_2024", "Avg_Spnd_Per_Dsg_Unt_Wghtd_2024", "Avg_Spnd_Per_Clm_2024", "Outlier_Flag_2024") AS "2024"
  ))
),
partb AS (
  SELECT 'part_b' AS program, trim(rtrim(trim("Brnd_Name"), '*')) AS brand_name, trim(rtrim(trim("Gnrc_Name"), '*')) AS generic_name, 'Overall' AS manufacturer,
    CAST(NULL AS INTEGER) AS manufacturers, trim("HCPCS_Cd") AS hcpcs_code, CAST(year AS SMALLINT) AS year,
    TRY_CAST(spending AS DOUBLE) AS total_spending, TRY_CAST(units AS DOUBLE) AS dosage_units, TRY_CAST(claims AS DOUBLE) AS claims,
    TRY_CAST(benes AS DOUBLE) AS benes, TRY_CAST(per_unit AS DOUBLE) AS avg_spend_per_unit, TRY_CAST(per_claim AS DOUBLE) AS avg_spend_per_claim,
    TRY_CAST(per_bene AS DOUBLE) AS avg_spend_per_bene, outlier = '1' AS outlier,
    TRY_CAST("Chg_Avg_Spndng_Per_Dsg_Unt_23_24" AS DOUBLE) AS unit_price_change_1y, TRY_CAST("CAGR_Avg_Spnd_Per_Dsg_Unt_20_24" AS DOUBLE) AS unit_price_cagr
  FROM read_csv('{{raw}}/partb_spending.csv', header = true, all_varchar = true) UNPIVOT INCLUDE NULLS ((spending, units, claims, benes, per_unit, per_claim, per_bene, outlier) FOR year IN (
    ("Tot_Spndng_2020", "Tot_Dsg_Unts_2020", "Tot_Clms_2020", "Tot_Benes_2020", "Avg_Spndng_Per_Dsg_Unt_2020", "Avg_Spndng_Per_Clm_2020", "Avg_Spndng_Per_Bene_2020", "Outlier_Flag_2020") AS "2020",
    ("Tot_Spndng_2021", "Tot_Dsg_Unts_2021", "Tot_Clms_2021", "Tot_Benes_2021", "Avg_Spndng_Per_Dsg_Unt_2021", "Avg_Spndng_Per_Clm_2021", "Avg_Spndng_Per_Bene_2021", "Outlier_Flag_2021") AS "2021",
    ("Tot_Spndng_2022", "Tot_Dsg_Unts_2022", "Tot_Clms_2022", "Tot_Benes_2022", "Avg_Spndng_Per_Dsg_Unt_2022", "Avg_Spndng_Per_Clm_2022", "Avg_Spndng_Per_Bene_2022", "Outlier_Flag_2022") AS "2022",
    ("Tot_Spndng_2023", "Tot_Dsg_Unts_2023", "Tot_Clms_2023", "Tot_Benes_2023", "Avg_Spndng_Per_Dsg_Unt_2023", "Avg_Spndng_Per_Clm_2023", "Avg_Spndng_Per_Bene_2023", "Outlier_Flag_2023") AS "2023",
    ("Tot_Spndng_2024", "Tot_Dsg_Unts_2024", "Tot_Clms_2024", "Tot_Benes_2024", "Avg_Spndng_Per_Dsg_Unt_2024", "Avg_Spndng_Per_Clm_2024", "Avg_Spndng_Per_Bene_2024", "Outlier_Flag_2024") AS "2024"
  ))
)
SELECT row_number() OVER (ORDER BY program, brand_name, generic_name, manufacturer, hcpcs_code, year) AS id, *
FROM (SELECT * FROM partd UNION ALL SELECT * FROM medicaid UNION ALL SELECT * FROM partb)
WHERE total_spending IS NOT NULL
