-- Doctors and Clinicians Utilization Data (Care Compare):
-- one row per clinician (NPI) x procedure category.
-- CMS reports exact integer counts for volumes >= 11 alongside a national specialty percentile,
-- and suppresses volumes of 1 to 10 as the string '1-10' (here procedure_count is NULL and
-- is_low_volume is true so numeric sums never treat suppressed counts as zero).
-- 17 rows in the source repeat (NPI, Procedure_Category) under two Ind_PAC_IDs with identical
-- counts; keep one row per (npi, procedure_category).
SELECT
  CAST(trim("NPI") AS BIGINT) AS npi,
  trim("Procedure_Category") AS procedure_category,
  TRY_CAST(trim("Count") AS INTEGER) AS procedure_count,
  trim("Count") = '1-10' AS is_low_volume,
  trim("Count") AS count_display,
  TRY_CAST(trim("Percentile") AS SMALLINT) AS percentile,
  trim("Profile_Display_Indicator") = 'Y' AS profile_display
FROM read_csv('{{raw}}/dac/utilization.csv', header = true, all_varchar = true)
WHERE regexp_full_match(trim("NPI"), '\d{10}')
  AND nullif(trim("Procedure_Category"), '') IS NOT NULL
QUALIFY row_number() OVER (
  PARTITION BY trim("NPI"), trim("Procedure_Category")
  ORDER BY TRY_CAST(trim("Count") AS INTEGER) DESC NULLS LAST, (trim("Profile_Display_Indicator") = 'Y') DESC, trim("Ind_PAC_ID")
) = 1
