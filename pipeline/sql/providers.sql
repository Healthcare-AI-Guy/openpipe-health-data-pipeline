-- NPPES monthly file → one row per active NPI, with its primary taxonomy resolved to a specialty.
WITH tax AS (
  SELECT "Code" AS code, trim("Classification") AS classification, nullif(trim("Specialization"), '') AS specialization
  FROM read_csv('{{raw}}/nucc_taxonomy.csv', header = true, all_varchar = true)
),
src AS (
  SELECT *, {{primary_taxonomy}} AS primary_taxonomy,
    coalesce("Provider Business Practice Location Address Country Code (If outside U.S.)", 'US') IN ('US','UM','PR','GU','AS','VI','MP','FM','MH','PW') AS domestic,
    upper(trim("Provider Business Practice Location Address State Name")) AS practice_state,
    left(trim("Provider Business Practice Location Address Postal Code"), 5) AS practice_zip
  FROM read_csv('{{raw}}/nppes/npidata.csv', header = true, all_varchar = true, parallel = true)
  WHERE "Entity Type Code" IN ('1', '2') -- blank = deactivated NPI
)
SELECT
  CAST("NPI" AS BIGINT) AS npi,
  CASE "Entity Type Code" WHEN '1' THEN 'I' ELSE 'O' END AS entity_type,
  -- A handful of registry rows have no legal name at all; fall back so the row stays findable by NPI.
  coalesce(
    nullif(CASE WHEN "Entity Type Code" = '1'
      THEN trim(concat_ws(' ', nullif("Provider First Name", ''), nullif("Provider Last Name (Legal Name)", '')))
      ELSE trim("Provider Organization Name (Legal Business Name)")
    END, ''),
    nullif(trim("Provider Other Organization Name"), ''),
    'NPI ' || "NPI"
  ) AS name,
  nullif(trim("Provider First Name"), '') AS first_name,
  nullif(trim("Provider Last Name (Legal Name)"), '') AS last_name,
  nullif(trim("Provider Organization Name (Legal Business Name)"), '') AS org_name,
  nullif(trim("Provider Credential Text"), '') AS credentials,
  nullif("Provider Sex Code", '') AS sex,
  nullif(primary_taxonomy, '') AS taxonomy_code,
  tax.classification AS specialty,
  tax.specialization AS subspecialty,
  nullif(trim("Provider First Line Business Practice Location Address"), '') AS address1,
  nullif(trim("Provider Second Line Business Practice Location Address"), '') AS address2,
  nullif(trim("Provider Business Practice Location Address City Name"), '') AS city,
  CASE WHEN (domestic OR practice_state IN ('AA','AE','AP')) AND regexp_full_match(practice_state, '[A-Z]{2}')
    THEN practice_state END AS state,
  CASE WHEN regexp_full_match(practice_zip, '[0-9]{5}') AND (
    domestic OR (practice_state = 'AA' AND left(practice_zip, 3) = '340')
    OR (practice_state = 'AE' AND left(practice_zip, 3) BETWEEN '090' AND '098')
    OR (practice_state = 'AP' AND left(practice_zip, 3) BETWEEN '962' AND '966')
  ) THEN practice_zip END AS zip5,
  nullif(trim("Provider Business Practice Location Address Telephone Number"), '') AS phone,
  CAST(try_strptime("Provider Enumeration Date", '%m/%d/%Y') AS DATE) AS enumeration_date,
  CAST(try_strptime("Last Update Date", '%m/%d/%Y') AS DATE) AS last_updated
FROM src
LEFT JOIN tax ON tax.code = src.primary_taxonomy
