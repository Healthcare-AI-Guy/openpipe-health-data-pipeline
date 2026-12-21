WITH services AS (
  SELECT CAST(Rndrng_NPI AS BIGINT) AS npi, HCPCS_Cd AS hcpcs_code,
    CAST(regexp_extract(filename, '([0-9]{4})[.]csv$', 1) AS SMALLINT) AS year,
    Place_Of_Srvc AS place, CAST(Tot_Srvcs AS DOUBLE) AS volume
  FROM read_csv(['{{raw}}/medicare_service_2022.csv','{{raw}}/medicare_service_2023.csv'], header=true, all_varchar=true, filename=true)
  UNION ALL
  SELECT npi, hcpcs_code, year, place_of_service, tot_srvcs
  FROM read_parquet('{{parquet}}/medicare_service.parquet')
)
SELECT npi, hcpcs_code, year, sum(volume) AS tot_srvcs,
  sum(volume) FILTER (WHERE place = 'O') AS office_srvcs,
  sum(volume) FILTER (WHERE place = 'F') AS facility_srvcs
FROM services
WHERE valid_npi(npi)
GROUP BY npi, hcpcs_code, year
