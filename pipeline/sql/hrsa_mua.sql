-- HRSA Medically Underserved Areas and Populations (MUA/P).
-- Collapsed from census-tract/subdivision components to one row per (mua_id, county_fips),
-- with counts_once marking the primary county of a multi-county MUA/P designation.
WITH raw_mua AS (
  SELECT
    trim("MUA/P ID") AS mua_id,
    -- XXXXX (no county matched; every Connecticut component): the MUA/P area code (tract 11 digits,
    -- county subdivision 10, county 5) starts with the county FIPS.
    coalesce(
      CASE WHEN regexp_matches(trim("Common State County FIPS Code"), '^[0-9]{5}$') THEN trim("Common State County FIPS Code") END,
      CASE WHEN regexp_matches(trim("State and County Federal Information Processing Standard Code"), '^[0-9]{5}$')
        THEN trim("State and County Federal Information Processing Standard Code") END,
      CASE WHEN regexp_matches(trim("MUA/P Area Code"), '^[0-9]{5}([0-9]{5,6})?$') THEN left(trim("MUA/P Area Code"), 5) END
    ) AS county_fips,
    nullif(trim("MUA/P Service Area Name"), '') AS service_area_name,
    nullif(trim("Designation Type"), '') AS designation_type,
    nullif(trim("Population Type"), '') AS population_type,
    CASE lower(trim("MUA/P Status Description"))
      WHEN 'designated' THEN 'designated'
      WHEN 'proposed for withdrawal' THEN 'proposed_for_withdrawal'
      WHEN 'withdrawn' THEN 'withdrawn'
      ELSE lower(trim("MUA/P Status Description"))
    END AS status,
    -- 0.00 means HRSA did not score the designation (most Governor's Exceptions and some old MUAs):
    -- a real IMU cannot be 0, and as 0 it would rank first as "most underserved" and pass any max_imu.
    CASE
      WHEN TRY_CAST(nullif(trim("IMU Score"), '') AS DOUBLE) > 0 AND TRY_CAST(nullif(trim("IMU Score"), '') AS DOUBLE) <= 100
      THEN TRY_CAST(nullif(trim("IMU Score"), '') AS DOUBLE)
    END AS imu_score,
    CASE
      WHEN TRY_CAST(nullif(trim("Percent of Population with Incomes at or Below 100 Percent of the U.S. Federal Poverty Level"), '') AS DOUBLE) BETWEEN 0 AND 100
      THEN TRY_CAST(nullif(trim("Percent of Population with Incomes at or Below 100 Percent of the U.S. Federal Poverty Level"), '') AS DOUBLE)
    END AS poverty_pct,
    CASE
      WHEN TRY_CAST(nullif(trim("Percentage of Population Age 65 and Over"), '') AS DOUBLE) BETWEEN 0 AND 100
      THEN TRY_CAST(nullif(trim("Percentage of Population Age 65 and Over"), '') AS DOUBLE)
    END AS elderly_pct,
    TRY_CAST(nullif(trim("Infant Mortality Rate"), '') AS DOUBLE) AS infant_mortality_rate,
    TRY_CAST(nullif(trim("Ratio of Providers per 1000 Population"), '') AS DOUBLE) AS providers_per_1000,
    CAST(round(TRY_CAST(nullif(trim("Designation Population in a Medically Underserved Area/Population (MUA/P)"), '') AS DOUBLE)) AS INTEGER) AS designated_population,
    nullif(trim("Rural Status Description"), '') AS rural_status,
    nullif(trim("Medically Underserved Area/Population (MUA/P) Metropolitan Description"), '') AS metropolitan,
    upper(coalesce(nullif(trim("Common State Abbreviation"), ''), nullif(trim("Primary State Abbreviation"), ''))) AS state,
    nullif(nullif(trim("Common County Name"), ''), 'Not Determined') AS county_name,
    coalesce(
      TRY_CAST(nullif(trim("Designation Date"), '') AS DATE),
      TRY_STRPTIME(nullif(trim("MUA/P Designation Date String"), ''), '%m/%d/%Y')::DATE
    ) AS designation_date,
    coalesce(
      TRY_CAST(nullif(trim("MUA/P Update Date"), '') AS DATE),
      TRY_STRPTIME(nullif(trim("MUA/P Update Date String"), ''), '%m/%d/%Y')::DATE
    ) AS update_date,
    coalesce(
      TRY_CAST(nullif(trim("Medically Underserved Area/Population (MUA/P) Withdrawal Date"), '') AS DATE),
      TRY_STRPTIME(nullif(trim("Medically Underserved Area/Population (MUA/P) Withdrawal Date in Text Format"), ''), '%m/%d/%Y')::DATE
    ) AS withdrawn_date
  FROM read_csv(
    '{{raw}}/hrsa/mua.csv',
    header = true, all_varchar = true, delim = ',', quote = '"', escape = '"',
    null_padding = true, strict_mode = false
  )
  WHERE nullif(trim("MUA/P ID"), '') IS NOT NULL
),
by_county AS (
  SELECT
    mua_id,
    county_fips,
    arg_max(service_area_name, coalesce(update_date, DATE '1900-01-01')) AS service_area_name,
    arg_max(designation_type, coalesce(update_date, DATE '1900-01-01')) AS designation_type,
    arg_max(population_type, coalesce(update_date, DATE '1900-01-01')) AS population_type,
    arg_max(status, CASE status WHEN 'designated' THEN 3 WHEN 'proposed_for_withdrawal' THEN 2 ELSE 1 END) AS status,
    min(imu_score) AS imu_score,
    max(poverty_pct) AS poverty_pct,
    max(elderly_pct) AS elderly_pct,
    max(infant_mortality_rate) AS infant_mortality_rate,
    min(providers_per_1000) AS providers_per_1000,
    max(designated_population) AS designated_population,
    any_value(rural_status) AS rural_status,
    any_value(metropolitan) AS metropolitan,
    any_value(state) AS state,
    any_value(county_name) AS county_name,
    min(designation_date) AS designation_date,
    max(update_date) AS update_date,
    max(withdrawn_date) AS withdrawn_date,
    count(*)::INTEGER AS component_count
  FROM raw_mua
  WHERE county_fips IS NOT NULL AND county_fips <> '00000'
  GROUP BY mua_id, county_fips
)
SELECT
  mua_id,
  county_fips,
  service_area_name,
  designation_type,
  population_type,
  status,
  status IN ('designated', 'proposed_for_withdrawal') AS is_active,
  imu_score,
  poverty_pct,
  elderly_pct,
  infant_mortality_rate,
  providers_per_1000,
  designated_population,
  rural_status,
  metropolitan,
  state,
  county_name,
  designation_date,
  update_date,
  withdrawn_date,
  component_count,
  row_number() OVER (PARTITION BY mua_id ORDER BY component_count DESC, county_fips) = 1 AS counts_once
FROM by_county
