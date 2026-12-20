-- FDA Medical Device Establishment Registrations and Listings (openFDA bulk export).
-- Lake-only directory (~340k device listing rows across ~26k registered facilities).
WITH cleaned AS (
  SELECT
    nullif(trim(registration_number), '') AS registration_number,
    nullif(trim(fei_number), '') AS fei_number,
    nullif(trim(status_code), '') AS status_code,
    TRY_CAST(nullif(trim(reg_expiry_date_year), '') AS SMALLINT) AS reg_expiry_year,
    CASE upper(trim(coalesce(initial_importer_flag, ''))) WHEN 'Y' THEN true WHEN 'N' THEN false END AS initial_importer,
    nullif(trim(firm_name), '') AS firm_name,
    nullif(trim(owner_operator_number), '') AS owner_operator_number,
    nullif(trim(owner_operator_name), '') AS owner_operator_name,
    nullif(trim(establishment_type), '') AS establishment_type,
    nullif(trim(proprietary_name), '') AS proprietary_name,
    nullif(upper(trim(k_number)), '') AS k_number,
    nullif(upper(trim(pma_number)), '') AS pma_number,
    nullif(upper(trim(product_code)), '') AS product_code,
    nullif(upper(trim(product_codes)), '') AS product_codes,
    nullif(trim(device_name), '') AS device_name,
    nullif(trim(device_class), '') AS device_class,
    nullif(trim(medical_specialty_description), '') AS medical_specialty,
    nullif(trim(city), '') AS city,
    CASE WHEN length(trim(coalesce(state, ''))) = 2 AND upper(trim(state)) ~ '^[A-Z]{2}$' THEN upper(trim(state)) END AS state,
    CASE
      WHEN upper(trim(coalesce(country_code, ''))) = 'US'
       AND length(regexp_replace(coalesce(postal_code, ''), '[^0-9]', '', 'g')) >= 5
      THEN left(regexp_replace(postal_code, '[^0-9]', '', 'g'), 5)
    END AS zip5,
    CASE WHEN length(trim(coalesce(country_code, ''))) = 2 THEN upper(trim(country_code)) END AS country_code
  FROM read_ndjson('{{raw}}/fda/device_registrations.v2.ndjson')
)
SELECT
  row_number() OVER (ORDER BY registration_number NULLS LAST, product_code NULLS LAST, k_number NULLS LAST, proprietary_name NULLS LAST)::BIGINT AS id,
  *
FROM cleaned
