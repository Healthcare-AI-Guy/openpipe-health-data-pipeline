-- Medicaid State Drug Utilization Data (SDUD): outpatient drugs paid for by state Medicaid programs,
-- per state × quarter × NDC × delivery system (fee-for-service or managed care).
--
-- Three things the raw file needs:
--   1. State 'XX' is CMS's own national total of the state rows. It is dropped, or every sum would double.
--   2. A row with "Suppression Used" = true has fewer than 11 prescriptions and no figures. It is kept, with NULL measures.
--   3. Product names are cut to 10 characters ("EMGALITY P"). Full names come from the FDA NDC Directory by the
--      9-digit labeler+product code, and are then spelled the way partd_drug spells them wherever the drug exists
--      there, so brand_name and generic_name join to the Part D tables. name_source says which spelling a row got.
-- The name key folds case, punctuation, "Hydrochloride"/"HCl" and "A and B"/"A/B".
WITH fda AS (
  SELECT
    lpad(split_part(r.product_ndc, '-', 1), 5, '0') || lpad(split_part(r.product_ndc, '-', 2), 4, '0') AS ndc9,
    trim(r.brand_name) AS brand_name,
    trim(r.generic_name) AS generic_name,
    trim(r.labeler_name) AS labeler,
    list_aggregate(list_sort(list_transform(r.active_ingredients, lambda x: x.name)), 'string_agg', '/') AS ingredients
  -- The file is one JSON object of about 250 MB. A limit near 2 GB makes DuckDB issue a read that macOS rejects.
  FROM (SELECT unnest(results) AS r FROM read_json('{{raw}}/fda_ndc/ndc.json', maximum_object_size = 1000000000))
  WHERE r.brand_name IS NOT NULL OR r.generic_name IS NOT NULL
  QUALIFY row_number() OVER (PARTITION BY ndc9 ORDER BY r.product_ndc, r.brand_name NULLS LAST, r.generic_name NULLS LAST, r.labeler_name NULLS LAST, r.product_id) = 1
),
fda_keyed AS (
  SELECT *,
    trim(regexp_replace(regexp_replace(replace(replace(replace(replace(replace(replace(replace(upper(brand_name), 'HYDROCHLORIDE', 'HCL'), 'HYDROBROMIDE', 'HBR'), ' AND ', '/'), ', ', '/'), ' / ', '/'), '-', ' '), ' WITH ', '/'), '[^A-Z0-9/]+', ' ', 'g'), ' +', ' ', 'g')) AS brand_key,
    trim(regexp_replace(regexp_replace(replace(replace(replace(replace(replace(replace(replace(upper(generic_name), 'HYDROCHLORIDE', 'HCL'), 'HYDROBROMIDE', 'HBR'), ' AND ', '/'), ', ', '/'), ' / ', '/'), '-', ' '), ' WITH ', '/'), '[^A-Z0-9/]+', ' ', 'g'), ' +', ' ', 'g')) AS generic_key,
    trim(regexp_replace(regexp_replace(replace(replace(replace(replace(replace(replace(replace(upper(ingredients), 'HYDROCHLORIDE', 'HCL'), 'HYDROBROMIDE', 'HBR'), ' AND ', '/'), ', ', '/'), ' / ', '/'), '-', ' '), ' WITH ', '/'), '[^A-Z0-9/]+', ' ', 'g'), ' +', ' ', 'g')) AS ingredient_key
  FROM fda
),
partd AS (
  SELECT brand_name, generic_name, sum(tot_claims) AS claims,
    trim(regexp_replace(regexp_replace(replace(replace(replace(replace(replace(replace(replace(upper(brand_name), 'HYDROCHLORIDE', 'HCL'), 'HYDROBROMIDE', 'HBR'), ' AND ', '/'), ', ', '/'), ' / ', '/'), '-', ' '), ' WITH ', '/'), '[^A-Z0-9/]+', ' ', 'g'), ' +', ' ', 'g')) AS brand_key,
    trim(regexp_replace(regexp_replace(replace(replace(replace(replace(replace(replace(replace(upper(generic_name), 'HYDROCHLORIDE', 'HCL'), 'HYDROBROMIDE', 'HBR'), ' AND ', '/'), ', ', '/'), ' / ', '/'), '-', ' '), ' WITH ', '/'), '[^A-Z0-9/]+', ' ', 'g'), ' +', ' ', 'g')) AS generic_key
  FROM read_parquet('{{parquet}}/partd_drug.parquet')
  GROUP BY 1, 2
),
-- A Part D brand under its most-prescribed generic name; a Part D generic under its unbranded product when one exists.
partd_brand AS (
  SELECT brand_key AS k, arg_max(brand_name, claims) AS brand_name, arg_max(generic_name, claims) AS generic_name FROM partd GROUP BY 1
),
partd_generic AS (
  SELECT generic_key AS k, arg_max(generic_name, claims) AS generic_name,
    coalesce(arg_max(brand_name, claims) FILTER (upper(brand_name) = upper(generic_name)), arg_max(brand_name, claims)) AS brand_name
  FROM partd GROUP BY 1
),
sdud AS (
  SELECT
    "State" AS state,
    CAST("Year" AS SMALLINT) AS year,
    CAST("Quarter" AS SMALLINT) AS quarter,
    CASE "Utilization Type" WHEN 'FFSU' THEN 'FFS' WHEN 'MCOU' THEN 'MCO' END AS utilization_type,
    "NDC" AS ndc,
    nullif(trim("Product Name"), '') AS product_name,
    "Suppression Used" = 'true' AS suppressed,
    TRY_CAST("Number of Prescriptions" AS BIGINT) AS prescriptions,
    TRY_CAST("Units Reimbursed" AS DOUBLE) AS units,
    TRY_CAST("Total Amount Reimbursed" AS DOUBLE) AS total_reimbursed,
    TRY_CAST("Medicaid Amount Reimbursed" AS DOUBLE) AS medicaid_reimbursed,
    TRY_CAST("Non Medicaid Amount Reimbursed" AS DOUBLE) AS non_medicaid_reimbursed
  FROM read_csv(['{{raw}}/sdud_2024.csv', '{{raw}}/sdud_2025.csv'], header = true, all_varchar = true, delim = ',', quote = '"', escape = '"')
  WHERE "State" <> 'XX'
),
names AS (
  SELECT n.ndc9,
    coalesce(b.brand_name, g.brand_name, i.brand_name, p.brand_name) AS partd_brand,
    coalesce(b.generic_name, g.generic_name, i.generic_name, p.generic_name) AS partd_generic,
    f.brand_name AS fda_brand, f.generic_name AS fda_generic, f.labeler, n.product_name
  FROM (SELECT left(ndc, 9) AS ndc9, max(product_name) AS product_name FROM sdud GROUP BY 1) n
  LEFT JOIN fda_keyed f ON f.ndc9 = n.ndc9
  LEFT JOIN partd_brand b ON b.k = f.brand_key
  LEFT JOIN partd_generic g ON g.k = f.generic_key
  LEFT JOIN partd_generic i ON i.k = f.ingredient_key
  -- Not in the FDA directory (discontinued products): a short SDUD name that is exactly a Part D brand is safe to use.
  LEFT JOIN partd_brand p ON f.ndc9 IS NULL AND length(n.product_name) < 10
    AND p.k = trim(regexp_replace(regexp_replace(replace(upper(n.product_name), '-', ' '), '[^A-Z0-9/]+', ' ', 'g'), ' +', ' ', 'g'))
)
SELECT
  s.state, s.year, s.quarter, s.utilization_type, s.ndc, s.product_name,
  CASE
    WHEN n.partd_brand IS NOT NULL THEN n.partd_brand
    WHEN n.fda_brand IS NOT NULL OR n.fda_generic IS NOT NULL THEN
      array_to_string(list_transform(string_split(lower(coalesce(n.fda_brand, n.fda_generic)), ' '), lambda w: upper(w[1]) || w[2:]), ' ')
    ELSE array_to_string(list_transform(string_split(lower(coalesce(s.product_name, 'Unknown')), ' '), lambda w: upper(w[1]) || w[2:]), ' ')
  END AS brand_name,
  CASE
    WHEN n.partd_brand IS NOT NULL THEN n.partd_generic
    WHEN n.fda_generic IS NOT NULL THEN array_to_string(list_transform(string_split(lower(n.fda_generic), ' '), lambda w: upper(w[1]) || w[2:]), ' ')
  END AS generic_name,
  CASE WHEN n.partd_brand IS NOT NULL THEN 'partd' WHEN n.fda_brand IS NOT NULL OR n.fda_generic IS NOT NULL THEN 'fda' ELSE 'sdud' END AS name_source,
  n.labeler,
  s.suppressed, s.prescriptions, s.units, s.total_reimbursed, s.medicaid_reimbursed, s.non_medicaid_reimbursed
FROM sdud s
LEFT JOIN names n ON n.ndc9 = left(s.ndc, 9)
