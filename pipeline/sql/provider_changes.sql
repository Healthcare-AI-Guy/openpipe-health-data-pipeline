-- Each month is read on its own: one combined copy of both needs over 8 GB of temporary disk.
WITH previous AS (
  SELECT "NPI"::BIGINT AS npi, "Entity Type Code" AS entity,
    nullif(trim("Provider First Line Business Practice Location Address"), '') AS address1,
    nullif(trim("Provider Second Line Business Practice Location Address"), '') AS address2,
    upper(trim("Provider Business Practice Location Address City Name")) AS city,
    upper(trim("Provider Business Practice Location Address State Name")) AS state,
    left(trim("Provider Business Practice Location Address Postal Code"), 5) AS zip5,
    upper(trim(concat_ws(' ', nullif(trim("Authorized Official First Name"), ''), nullif(trim("Authorized Official Last Name"), '')))) AS official
  FROM read_csv('{{raw}}/npidata_previous.csv', header=true, all_varchar=true)
  WHERE "Entity Type Code" IN ('1','2') AND "Provider Business Practice Location Address Country Code (If outside U.S.)"='US'
), current AS (
  SELECT "NPI"::BIGINT AS npi, "Entity Type Code" AS entity,
    nullif(trim("Provider First Line Business Practice Location Address"), '') AS address1,
    nullif(trim("Provider Second Line Business Practice Location Address"), '') AS address2,
    upper(trim("Provider Business Practice Location Address City Name")) AS city,
    upper(trim("Provider Business Practice Location Address State Name")) AS state,
    left(trim("Provider Business Practice Location Address Postal Code"), 5) AS zip5,
    upper(trim(concat_ws(' ', nullif(trim("Authorized Official First Name"), ''), nullif(trim("Authorized Official Last Name"), '')))) AS official
  FROM read_csv('{{raw}}/npidata_dec.csv', header=true, all_varchar=true)
  WHERE "Entity Type Code" IN ('1','2') AND "Provider Business Practice Location Address Country Code (If outside U.S.)"='US'
), changes AS (
  SELECT p.npi, DATE '{{npi_before}}' AS previous_as_of, DATE '{{npi_after}}' AS as_of,
    p.state AS previous_state, c.state, p.zip5 AS previous_zip5, c.zip5,
    (p.zip5 <> c.zip5 OR p.state <> c.state OR
      regexp_replace(upper(concat_ws(' ',p.address1,p.address2)), '[^A-Z0-9]', '', 'g') <>
      regexp_replace(upper(concat_ws(' ',c.address1,c.address2)), '[^A-Z0-9]', '', 'g')) AS address_changed,
    CASE WHEN c.entity='2' AND p.official<>'' AND c.official<>'' THEN p.official <> c.official END AS official_changed
  FROM current c JOIN previous p USING(npi)
  WHERE regexp_full_match(p.state,'[A-Z]{2}') AND regexp_full_match(p.zip5,'[0-9]{5}') AND regexp_full_match(c.state,'[A-Z]{2}') AND regexp_full_match(c.zip5,'[0-9]{5}')
)
SELECT * FROM changes WHERE address_changed OR official_changed
