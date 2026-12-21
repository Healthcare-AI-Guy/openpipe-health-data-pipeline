-- Open Payments general payments, aggregated to clinician × paying company.
-- Research payments and ownership interests are separate: open_payments_research and open_payments_ownership.
SELECT
  CAST("Covered_Recipient_NPI" AS BIGINT) AS npi,
  CAST({{year}} AS SMALLINT) AS year,
  trim("Applicable_Manufacturer_or_Applicable_GPO_Making_Payment_Name") AS company,
  sum(TRY_CAST("Total_Amount_of_Payment_USDollars" AS DOUBLE)) AS total_amount,
  CAST(sum(coalesce(TRY_CAST("Number_of_Payments_Included_in_Total_Amount" AS INTEGER), 1)) AS INTEGER) AS payment_count,
  mode("Nature_of_Payment_or_Transfer_of_Value") AS top_nature
FROM read_csv('{{raw}}/open_payments/{{year}}/general.csv', header = true, all_varchar = true)
WHERE TRY_CAST("Covered_Recipient_NPI" AS BIGINT) IS NOT NULL
  AND "Applicable_Manufacturer_or_Applicable_GPO_Making_Payment_Name" <> ''
  AND TRY_CAST("Total_Amount_of_Payment_USDollars" AS DOUBLE) IS NOT NULL
GROUP BY 1, 2, 3
