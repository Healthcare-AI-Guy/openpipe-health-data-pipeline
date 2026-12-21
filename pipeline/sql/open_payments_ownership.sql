-- Open Payments ownership and investment interests, one row per record: a stake in a manufacturer or purchasing
-- organization held by a physician or an immediate family member. amount_invested is what was put in during the year;
-- value_of_interest is what the whole stake is worth, so never add the two or sum value_of_interest across years.
SELECT
  CAST("Record_ID" AS BIGINT) AS record_id,
  CAST({{year}} AS SMALLINT) AS year,
  TRY_CAST("Physician_NPI" AS BIGINT) AS npi,
  nullif(trim(concat_ws(' ', "Physician_First_Name", "Physician_Last_Name")), '') AS name,
  CASE WHEN regexp_full_match("Recipient_State", '[A-Z]{2}') THEN "Recipient_State" END AS state,
  trim("Applicable_Manufacturer_or_Applicable_GPO_Making_Payment_Name") AS company,
  CASE "Interest_Held_by_Physician_or_an_Immediate_Family_Member"
    WHEN 'Physician Covered Recipient' THEN 'physician'
    WHEN 'Immediate family member' THEN 'immediate_family_member'
  END AS held_by,
  TRY_CAST("Total_Amount_Invested_USDollars" AS DOUBLE) AS amount_invested,
  TRY_CAST("Value_of_Interest" AS DOUBLE) AS value_of_interest,
  nullif(trim("Terms_of_Interest"), '') AS terms
FROM read_csv('{{raw}}/open_payments/{{year}}/ownership.csv', header = true, all_varchar = true)
