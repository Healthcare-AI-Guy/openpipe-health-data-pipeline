-- HRSA Health Professional Shortage Areas (HPSA): Primary Care, Mental Health, and Dental Health.
-- Source files carry one row per census-tract/subdivision component, repeating the designation-level
-- HPSA score, FTE, shortage and population on every component row. We collapse to one row per
-- (hpsa_id, discipline, county_fips) so county joins never fan out by census tract, while keeping
-- component_count and counts_once (true on the first county of a multi-county HPSA) so sums of
-- designated_population or fte_shortage can be de-duplicated cleanly.
WITH raw_hpsa AS (
  SELECT
    trim("HPSA ID") AS hpsa_id,
    CASE lower(trim("HPSA Discipline Class"))
      WHEN 'primary care' THEN 'primary_care'
      WHEN 'mental health' THEN 'mental_health'
      WHEN 'dental health' THEN 'dental'
    END AS discipline,
    -- HRSA writes XXXXX when it has not matched a component to a county (every Connecticut tract component,
    -- a few in Alaska). The component's geography ID (tract 11 digits, county subdivision 10, county 5) starts
    -- with the county FIPS, so take it from there rather than drop the row.
    coalesce(
      CASE WHEN regexp_matches(trim("Common State County FIPS Code"), '^[0-9]{5}$') THEN trim("Common State County FIPS Code") END,
      CASE WHEN regexp_matches(trim("State and County Federal Information Processing Standard Code"), '^[0-9]{5}$')
        THEN trim("State and County Federal Information Processing Standard Code") END,
      CASE WHEN regexp_matches(trim("HPSA Geography Identification Number"), '^[0-9]{5}([0-9]{5,6})?$')
        THEN left(trim("HPSA Geography Identification Number"), 5) END
    ) AS county_fips,
    nullif(trim("HPSA Name"), '') AS hpsa_name,
    CASE trim("Designation Type")
      WHEN 'HPSA Geographic' THEN 'Geographic HPSA'
      WHEN 'HPSA Geographic High Needs' THEN 'High Needs Geographic HPSA'
      ELSE nullif(trim("Designation Type"), '')
    END AS designation_type,
    nullif(trim("HPSA Population Type"), '') AS population_type,
    CASE lower(trim("HPSA Status"))
      WHEN 'designated' THEN 'designated'
      WHEN 'proposed for withdrawal' THEN 'proposed_for_withdrawal'
      WHEN 'withdrawn' THEN 'withdrawn'
      ELSE lower(trim("HPSA Status"))
    END AS status,
    TRY_CAST(nullif(trim("HPSA Score"), '') AS SMALLINT) AS hpsa_score,
    TRY_CAST(nullif(nullif(trim("PC MCTA Score"), ''), 'NA') AS SMALLINT) AS pc_mcta_score,
    TRY_CAST(nullif(trim("HPSA FTE"), '') AS DOUBLE) AS fte,
    TRY_CAST(nullif(trim("HPSA Shortage"), '') AS DOUBLE) AS fte_shortage,
    CAST(round(TRY_CAST(nullif(trim("HPSA Designation Population"), '') AS DOUBLE)) AS INTEGER) AS designated_population,
    CAST(round(TRY_CAST(nullif(trim("HPSA Estimated Underserved Population"), '') AS DOUBLE)) AS INTEGER) AS underserved_population,
    -- HRSA occasionally places a raw population count in the poverty % field (e.g. 41004.0); guard 0..100.
    CASE
      WHEN TRY_CAST(nullif(trim("% of Population Below 100% Poverty"), '') AS DOUBLE) BETWEEN 0 AND 100
      THEN TRY_CAST(nullif(trim("% of Population Below 100% Poverty"), '') AS DOUBLE)
    END AS poverty_pct,
    nullif(trim("HPSA Formal Ratio"), '') AS formal_ratio,
    nullif(trim("Rural Status"), '') AS rural_status,
    nullif(trim("Metropolitan Indicator"), '') AS metropolitan,
    upper(coalesce(nullif(trim("Common State Abbreviation"), ''), nullif(trim("Primary State Abbreviation"), ''))) AS state,
    nullif(nullif(trim("Common County Name"), ''), 'Not Determined') AS county_name,
    CASE
      WHEN length(regexp_replace(coalesce(nullif(trim("HPSA Postal Code"), ''), nullif(trim("Common Postal Code"), ''), ''), '[^0-9]', '', 'g')) >= 5
      THEN left(regexp_replace(coalesce(nullif(trim("HPSA Postal Code"), ''), nullif(trim("Common Postal Code"), ''), ''), '[^0-9]', '', 'g'), 5)
    END AS zip5,
    TRY_STRPTIME(nullif(trim("HPSA Designation Date"), ''), '%m/%d/%Y')::DATE AS designation_date,
    TRY_STRPTIME(nullif(trim("HPSA Designation Last Update Date"), ''), '%m/%d/%Y')::DATE AS last_update_date,
    TRY_STRPTIME(nullif(trim("Withdrawn Date"), ''), '%m/%d/%Y')::DATE AS withdrawn_date
  FROM read_csv(
    ['{{raw}}/hrsa/hpsa_pc.csv', '{{raw}}/hrsa/hpsa_mh.csv', '{{raw}}/hrsa/hpsa_dh.csv'],
    header = true, all_varchar = true, delim = ',', quote = '"', escape = '"',
    null_padding = true, strict_mode = false, union_by_name = true
  )
  WHERE nullif(trim("HPSA ID"), '') IS NOT NULL
),
by_county AS (
  SELECT
    hpsa_id,
    discipline,
    county_fips,
    arg_max(hpsa_name, coalesce(last_update_date, DATE '1900-01-01')) AS hpsa_name,
    arg_max(designation_type, coalesce(last_update_date, DATE '1900-01-01')) AS designation_type,
    arg_max(population_type, coalesce(last_update_date, DATE '1900-01-01')) AS population_type,
    arg_max(status, CASE status WHEN 'designated' THEN 3 WHEN 'proposed_for_withdrawal' THEN 2 ELSE 1 END) AS status,
    max(hpsa_score) AS hpsa_score,
    max(pc_mcta_score) AS pc_mcta_score,
    max(fte) AS fte,
    max(fte_shortage) AS fte_shortage,
    max(designated_population) AS designated_population,
    max(underserved_population) AS underserved_population,
    max(poverty_pct) AS poverty_pct,
    mode(formal_ratio ORDER BY formal_ratio) AS formal_ratio,
    mode(rural_status ORDER BY rural_status) AS rural_status,
    mode(metropolitan ORDER BY metropolitan) AS metropolitan,
    mode(state ORDER BY state) AS state,
    mode(county_name ORDER BY county_name) AS county_name,
    mode(zip5 ORDER BY zip5) AS zip5,
    min(designation_date) AS designation_date,
    max(last_update_date) AS last_update_date,
    max(withdrawn_date) AS withdrawn_date,
    count(*)::INTEGER AS component_count
  FROM raw_hpsa
  WHERE discipline IS NOT NULL AND county_fips IS NOT NULL AND county_fips <> '00000'
  GROUP BY hpsa_id, discipline, county_fips
)
SELECT
  hpsa_id,
  discipline,
  county_fips,
  hpsa_name,
  designation_type,
  population_type,
  status,
  status IN ('designated', 'proposed_for_withdrawal') AS is_active,
  hpsa_score,
  pc_mcta_score,
  fte,
  fte_shortage,
  designated_population,
  underserved_population,
  poverty_pct,
  formal_ratio,
  rural_status,
  metropolitan,
  state,
  county_name,
  zip5,
  designation_date,
  last_update_date,
  withdrawn_date,
  component_count,
  row_number() OVER (PARTITION BY hpsa_id, discipline ORDER BY component_count DESC, county_fips) = 1 AS counts_once
FROM by_county
