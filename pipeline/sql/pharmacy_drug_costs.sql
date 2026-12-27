-- NADAC: what retail pharmacies pay for a drug on average, per unit and package code, from CMS's invoice survey.
-- The file repeats every price every week. This keeps the newest week, one row per NDC, with the first price
-- listed for that NDC in the same yearly file beside it.
WITH d AS (
  SELECT NDC AS ndc, trim("NDC Description") AS drug_name,
    TRY_CAST("NADAC Per Unit" AS DOUBLE) AS price_per_unit, "Pricing Unit" AS pricing_unit,
    CAST(try_strptime("Effective Date", '%m/%d/%Y') AS DATE) AS effective_date,
    CAST(try_strptime("As of Date", '%m/%d/%Y') AS DATE) AS as_of,
    "Classification for Rate Setting" AS classification, OTC = 'Y' AS over_the_counter,
    TRY_CAST("Corresponding Generic Drug NADAC Per Unit" AS DOUBLE) AS generic_price_per_unit
  FROM read_csv('{{raw}}/nadac.csv', header = true, all_varchar = true)
  WHERE regexp_full_match(NDC, '[0-9]{11}')
),
first_price AS (
  SELECT ndc, arg_min(price_per_unit, as_of) AS first_price_per_unit, min(as_of) AS first_as_of FROM d GROUP BY ndc
)
SELECT ndc, drug_name, price_per_unit, pricing_unit, effective_date, as_of,
  CASE WHEN classification LIKE 'B%' THEN 'brand' ELSE 'generic' END AS drug_type,
  over_the_counter, generic_price_per_unit, first_price_per_unit, first_as_of
FROM d JOIN first_price USING (ndc)
WHERE as_of = (SELECT max(as_of) FROM d) AND price_per_unit IS NOT NULL
QUALIFY row_number() OVER (PARTITION BY ndc ORDER BY effective_date DESC, price_per_unit) = 1
