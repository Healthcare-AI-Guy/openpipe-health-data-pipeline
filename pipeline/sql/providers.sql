-- NPPES monthly file → one row per active NPI, with its primary taxonomy resolved to a specialty.
WITH tax AS (
  SELECT "Code" AS code, trim("Classification") AS classification, nullif(trim("Specialization"), '') AS specialization
  FROM read_csv('{{raw}}/nucc_taxonomy.csv', header = true, all_varchar = true)
),
src AS (
  SELECT *, {{primary_taxonomy}} AS primary_taxonomy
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
  CASE WHEN length(trim("Provider Business Practice Location Address State Name")) = 2
    THEN upper(trim("Provider Business Practice Location Address State Name")) END AS state,
  CASE WHEN length("Provider Business Practice Location Address Postal Code") >= 5
    THEN left("Provider Business Practice Location Address Postal Code", 5) END AS zip5,
  nullif(trim("Provider Business Practice Location Address Telephone Number"), '') AS phone,
  CAST(try_strptime("Provider Enumeration Date", '%m/%d/%Y') AS DATE) AS enumeration_date,
  CAST(try_strptime("Last Update Date", '%m/%d/%Y') AS DATE) AS last_updated
FROM src
LEFT JOIN tax ON tax.code = src.primary_taxonomy
