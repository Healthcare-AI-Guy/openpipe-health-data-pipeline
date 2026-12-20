-- Medicare Opt Out Affidavits: clinicians who filed an affidavit to leave Medicare and contract
-- privately with their Medicare patients. One row per NPI. About 740 clinicians appear more than
-- once (an affidavit per state or Medicare contractor): the row with the newest effective date is
-- kept and `affidavits` says how many the file lists.
SELECT
  CAST("NPI" AS BIGINT) AS npi,
  nullif(trim("First Name"), '') AS first_name,
  nullif(trim("Last Name"), '') AS last_name,
  nullif(trim("Specialty"), '') AS specialty,
  CAST(try_strptime("Optout Effective Date", '%Y-%m-%d') AS DATE) AS optout_effective_date,
  CAST(try_strptime("Optout End Date", '%Y-%m-%d') AS DATE) AS optout_end_date,
  nullif(trim("First Line Street Address"), '') AS address1,
  nullif(trim("Second Line Street Address"), '') AS address2,
  nullif(trim("City Name"), '') AS city,
  CASE WHEN length(trim("State Code")) = 2 THEN upper(trim("State Code")) END AS state,
  CASE WHEN length(trim("Zip Code")) >= 5 THEN left(trim("Zip Code"), 5) END AS zip5,
  CASE "Eligible to Order and Refer" WHEN 'Y' THEN true WHEN 'N' THEN false END AS can_order_and_refer,
  CAST(try_strptime("Last Updated", '%Y-%m-%d') AS DATE) AS last_updated,
  CAST(count(*) OVER (PARTITION BY "NPI") AS SMALLINT) AS affidavits
FROM read_csv('{{raw}}/optouts.csv', header = true, all_varchar = true) o
WHERE valid_npi(TRY_CAST("NPI" AS BIGINT))
QUALIFY row_number() OVER (PARTITION BY "NPI" ORDER BY "Optout Effective Date" DESC, "Optout End Date" DESC, "State Code", "First Line Street Address", "Last Updated" DESC, o) = 1
