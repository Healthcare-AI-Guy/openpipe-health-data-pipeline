-- US Census Bureau, American Community Survey (ACS) 5-Year Estimates (2020-2024), County level.
-- Built from tables B01001 (age/sex), B01002 (median age), B19013 (median household income),
-- B17001 (poverty) and B27001 (health insurance coverage).
SELECT
  right(trim(geo_id), 5) AS county_fips,
  upper(trim(state)) AS state,
  trim(geo_name) AS county_name,
  CAST({{year}} AS SMALLINT) AS acs_year,
  TRY_CAST(total_population AS INTEGER) AS total_population,
  TRY_CAST(pop_under_18 AS INTEGER) AS pop_under_18,
  TRY_CAST(pop_65_plus AS INTEGER) AS pop_65_plus,
  TRY_CAST(pop_75_plus AS INTEGER) AS pop_75_plus,
  round(100.0 * TRY_CAST(pop_under_18 AS DOUBLE) / nullif(TRY_CAST(total_population AS DOUBLE), 0), 2) AS pct_under_18,
  round(100.0 * TRY_CAST(pop_65_plus AS DOUBLE) / nullif(TRY_CAST(total_population AS DOUBLE), 0), 2) AS pct_65_plus,
  round(100.0 * TRY_CAST(pop_75_plus AS DOUBLE) / nullif(TRY_CAST(total_population AS DOUBLE), 0), 2) AS pct_75_plus,
  TRY_CAST(median_age AS DOUBLE) AS median_age,
  TRY_CAST(median_household_income AS INTEGER) AS median_household_income,
  TRY_CAST(poverty_universe AS INTEGER) AS poverty_universe,
  TRY_CAST(poverty_pop AS INTEGER) AS poverty_pop,
  round(100.0 * TRY_CAST(poverty_pop AS DOUBLE) / nullif(TRY_CAST(poverty_universe AS DOUBLE), 0), 2) AS poverty_pct,
  TRY_CAST(insurance_universe AS INTEGER) AS insurance_universe,
  TRY_CAST(uninsured_pop AS INTEGER) AS uninsured_pop,
  round(100.0 * TRY_CAST(uninsured_pop AS DOUBLE) / nullif(TRY_CAST(insurance_universe AS DOUBLE), 0), 2) AS uninsured_pct
FROM read_csv('{{raw}}/census/acs_2024_5yr_county.csv', header = true, all_varchar = true)
WHERE geo_id LIKE '0500000US%' AND length(right(trim(geo_id), 5)) = 5
