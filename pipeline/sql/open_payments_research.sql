-- Open Payments research payments, one row per payment record as CMS publishes it.
-- Most of this money goes to institutions, which have no NPI: npi is set only when a clinician was paid directly and
-- ccn only when a teaching hospital was. pi_npi is the first principal investigator; the money went to the recipient,
-- not to them. About 2,000 records name more than one investigator (pi_count).
SELECT
  CAST("Record_ID" AS BIGINT) AS record_id,
  CAST({{year}} AS SMALLINT) AS year,
  trim("Applicable_Manufacturer_or_Applicable_GPO_Making_Payment_Name") AS company,
  CASE "Covered_Recipient_Type"
    WHEN 'Covered Recipient Physician' THEN 'physician'
    WHEN 'Covered Recipient Non-Physician Practitioner' THEN 'non_physician_practitioner'
    WHEN 'Covered Recipient Teaching Hospital' THEN 'teaching_hospital'
    WHEN 'Non-covered Recipient Entity' THEN 'other_organization'
    WHEN 'Non-covered Recipient Individual' THEN 'other_individual'
  END AS recipient_type,
  coalesce(
    nullif(trim("Teaching_Hospital_Name"), ''),
    nullif(trim("Noncovered_Recipient_Entity_Name"), ''),
    nullif(trim(concat_ws(' ', "Covered_Recipient_First_Name", "Covered_Recipient_Last_Name")), '')
  ) AS recipient_name,
  TRY_CAST("Covered_Recipient_NPI" AS BIGINT) AS npi,
  CASE WHEN length(trim("Teaching_Hospital_CCN")) BETWEEN 1 AND 6 THEN lpad(trim("Teaching_Hospital_CCN"), 6, '0') END AS ccn,
  nullif(trim("Recipient_City"), '') AS city,
  CASE WHEN regexp_full_match("Recipient_State", '[A-Z]{2}') THEN "Recipient_State" END AS state,
  TRY_CAST("Principal_Investigator_1_NPI" AS BIGINT) AS pi_npi,
  CAST(len(list_filter([
    "Principal_Investigator_1_Last_Name", "Principal_Investigator_2_Last_Name", "Principal_Investigator_3_Last_Name",
    "Principal_Investigator_4_Last_Name", "Principal_Investigator_5_Last_Name"
  ], lambda name: name <> '')) AS INTEGER) AS pi_count,
  CASE WHEN regexp_full_match(upper(trim("ClinicalTrials_Gov_Identifier")), 'NCT[0-9]{8}')
       THEN upper(trim("ClinicalTrials_Gov_Identifier")) END AS nct_id,
  nullif(trim("Name_of_Study"), '') AS study_name,
  "Preclinical_Research_Indicator" = 'Yes' AS is_preclinical,
  CAST(try_strptime("Date_of_Payment", '%m/%d/%Y') AS DATE) AS payment_date,
  TRY_CAST("Total_Amount_of_Payment_USDollars" AS DOUBLE) AS amount
FROM read_csv('{{raw}}/open_payments/{{year}}/research.csv', header = true, all_varchar = true)
