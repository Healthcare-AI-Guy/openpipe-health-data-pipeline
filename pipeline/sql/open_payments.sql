-- Open Payments general payments, aggregated to clinician × paying company × program year (2024 and 2025).
-- Only payments to clinicians with an NPI: payments to teaching hospitals, which have none, are left out.
-- Research payments and ownership interests are separate: open_payments_research and open_payments_ownership.
-- Counted per kind of payment first: sorting every payment to settle ties needs over 8 GB of temporary disk.
WITH natures AS (
  SELECT
    CAST("Covered_Recipient_NPI" AS BIGINT) AS npi,
    CAST("Program_Year" AS SMALLINT) AS year,
    trim("Applicable_Manufacturer_or_Applicable_GPO_Making_Payment_Name") AS company,
    "Nature_of_Payment_or_Transfer_of_Value" AS nature,
    sum(TRY_CAST("Total_Amount_of_Payment_USDollars" AS DOUBLE)) AS amount,
    sum(coalesce(TRY_CAST("Number_of_Payments_Included_in_Total_Amount" AS INTEGER), 1)) AS payments,
    count(*) AS records
  FROM read_csv(['{{raw}}/open_payments/2024/general.csv', '{{raw}}/open_payments/{{year}}/general.csv'], header = true, all_varchar = true)
  WHERE TRY_CAST("Covered_Recipient_NPI" AS BIGINT) IS NOT NULL
    AND "Applicable_Manufacturer_or_Applicable_GPO_Making_Payment_Name" <> ''
    AND TRY_CAST("Total_Amount_of_Payment_USDollars" AS DOUBLE) IS NOT NULL
  GROUP BY 1, 2, 3, 4
)
SELECT npi, year, company,
  sum(amount) AS total_amount,
  CAST(sum(payments) AS INTEGER) AS payment_count,
  arg_max(nature, (records, nature)) FILTER (nature IS NOT NULL) AS top_nature
FROM natures
GROUP BY 1, 2, 3
