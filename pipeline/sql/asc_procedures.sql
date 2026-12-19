-- ASC covered surgical procedures (Addendum AA of the ASC payment system), with the meaning of each
-- payment indicator from Addendum DD1. One row per HCPCS code Medicare covers in an ambulatory
-- surgery center, including procedures whose payment is packaged into another procedure.
-- The file opens with a title that spans two lines and a copyright line, so rows are kept by shape
-- (a five-character code and a two-character payment indicator), not by line number.
-- The CPT short descriptors are not carried (AMA copyright); join to hcpcs for a description.
WITH aa AS (
  SELECT *
  FROM read_csv('{{raw}}/asc/addendum_aa.csv', header = false, auto_detect = false, parallel = false, null_padding = true, strict_mode = false,
    delim = ',', quote = '"', escape = '"',
    columns = {'code': 'VARCHAR', 'blank': 'VARCHAR', 'descriptor': 'VARCHAR', 'discounting': 'VARCHAR', 'indicator': 'VARCHAR', 'weight': 'VARCHAR', 'rate': 'VARCHAR'})
  WHERE regexp_matches(trim(code), '^[0-9A-Z]{5}$') AND regexp_matches(trim(indicator), '^[A-Z][0-9]$')
),
dd AS (
  SELECT trim(column0) AS indicator, trim(column1) AS meaning
  FROM read_csv('{{raw}}/asc/payment_indicators.csv', header = false, skip = 2, all_varchar = true, delim = ',', quote = '"', escape = '"')
)
SELECT
  trim(aa.code) AS hcpcs_code,
  CAST({{year}} AS SMALLINT) AS year,
  trim(aa.indicator) AS payment_indicator,
  dd.meaning AS payment_indicator_meaning,
  -- N1 = packaged into another procedure, D5 = deleted code: listed, but never paid on their own.
  trim(aa.indicator) NOT IN ('N1', 'D5') AS separately_paid,
  trim(aa.indicator) IN ('P2', 'P3', 'R2') AS office_based,
  -- An asterisk beside the code: the office-based designation is temporary (too few claims to settle it).
  coalesce(trim(aa.blank) LIKE '*%', false) AS office_based_temporary,
  trim(aa.indicator) = 'J8' AS device_intensive,
  CASE trim(aa.discounting) WHEN 'Y' THEN true WHEN 'N' THEN false END AS multiple_procedure_discount,
  TRY_CAST(replace(trim(aa.weight), ',', '') AS DOUBLE) AS payment_weight,
  TRY_CAST(replace(replace(trim(aa.rate), '$', ''), ',', '') AS DOUBLE) AS payment_rate
FROM aa
LEFT JOIN dd ON dd.indicator = trim(aa.indicator)
QUALIFY row_number() OVER (PARTITION BY trim(aa.code) ORDER BY trim(aa.indicator)) = 1
