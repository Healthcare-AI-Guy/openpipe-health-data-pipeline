WITH places AS (
  SELECT "NPI"::BIGINT AS npi,
    nullif(trim("Provider Secondary Practice Location Address- Address Line 1"), '') AS address1,
    nullif(trim("Provider Secondary Practice Location Address-  Address Line 2"), '') AS address2,
    nullif(trim("Provider Secondary Practice Location Address - City Name"), '') AS city,
    nullif(trim("Provider Secondary Practice Location Address - State Name"), '') AS region,
    nullif(trim("Provider Secondary Practice Location Address - Postal Code"), '') AS postal_code,
    trim("Provider Secondary Practice Location Address - Country Code (If outside U.S.)") AS country_code,
    nullif(trim("Provider Secondary Practice Location Address - Telephone Number"), '') AS phone,
    nullif(trim("Provider Secondary Practice Location Address - Telephone Extension"), '') AS extension,
    nullif(trim("Provider Practice Location Address - Fax Number"), '') AS fax,
    count(*)::INTEGER AS source_rows
  FROM read_csv('{{raw}}/nppes/pl.csv', header = true, all_varchar = true)
  GROUP BY ALL
)
SELECT p.*, CASE WHEN country_code IN ('US','UM','PR','GU','AS','VI','MP','FM','MH','PW')
    AND regexp_full_match(postal_code, '[0-9]{5}(-?[0-9]{4})?') AND left(postal_code, 5) <> '00000'
    THEN left(postal_code, 5) END AS zip5,
  row_number() OVER (PARTITION BY npi ORDER BY address1, address2, city, region, postal_code, country_code, phone, extension, fax)::INTEGER AS location_id
FROM places p
