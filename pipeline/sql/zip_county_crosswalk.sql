-- US Census Bureau 2020 ZCTA5-to-County Relationship File.
-- Bridges 5-digit ZIP/ZCTA tables (providers, hospitals, hospital_service_area, cdc_places_zcta,
-- census_acs_zcta) to 5-digit county FIPS tables (medicare_enrollment_county, ma_enrollment_county,
-- hrsa_hpsa, hrsa_mua, cdc_places_county, census_acs_county).
--
-- Connecticut: the 2020 file uses the eight old counties (09001-09015), while census_acs_county (ACS 2024)
-- and cdc_places_county (PLACES 2025) use the nine planning regions that replaced them in 2022
-- (09110-09190). county_fips_2022 carries the planning region for each Connecticut row, picked from the
-- ZCTA-to-county-subdivision (town) file: every town lies in one planning region, so the region is the one
-- holding most of this ZCTA's land inside the old county. Everywhere else county_fips_2022 = county_fips.
WITH state_fips_map(state_fips, state) AS (
  VALUES
    ('01','AL'),('02','AK'),('04','AZ'),('05','AR'),('06','CA'),('08','CO'),('09','CT'),('10','DE'),
    ('11','DC'),('12','FL'),('13','GA'),('15','HI'),('16','ID'),('17','IL'),('18','IN'),('19','IA'),
    ('20','KS'),('21','KY'),('22','LA'),('23','ME'),('24','MD'),('25','MA'),('26','MI'),('27','MN'),
    ('28','MS'),('29','MO'),('30','MT'),('31','NE'),('32','NV'),('33','NH'),('34','NJ'),('35','NM'),
    ('36','NY'),('37','NC'),('38','ND'),('39','OH'),('40','OK'),('41','OR'),('42','PA'),('44','RI'),
    ('45','SC'),('46','SD'),('47','TN'),('48','TX'),('49','UT'),('50','VT'),('51','VA'),('53','WA'),
    ('54','WV'),('55','WI'),('56','WY'),('60','AS'),('66','GU'),('69','MP'),('72','PR'),('78','VI')
),
pairs AS (
  SELECT
    lpad(trim(GEOID_ZCTA5_20), 5, '0') AS zip5,
    lpad(trim(GEOID_COUNTY_20), 5, '0') AS county_fips,
    left(lpad(trim(GEOID_COUNTY_20), 5, '0'), 2) AS state_fips,
    nullif(trim(NAMELSAD_COUNTY_20), '') AS county_name,
    TRY_CAST(AREALAND_ZCTA5_20 AS BIGINT) AS zcta_land_sqm,
    TRY_CAST(AREALAND_COUNTY_20 AS BIGINT) AS county_land_sqm,
    TRY_CAST(AREALAND_PART AS BIGINT) AS overlap_land_sqm,
    TRY_CAST(AREAWATER_PART AS BIGINT) AS overlap_water_sqm
  FROM read_csv('{{raw}}/census/zcta_county_2020.txt', delim = '|', header = true, all_varchar = true)
  WHERE nullif(trim(GEOID_ZCTA5_20), '') IS NOT NULL
    AND nullif(trim(GEOID_COUNTY_20), '') IS NOT NULL
    AND length(trim(GEOID_ZCTA5_20)) = 5
    AND length(trim(GEOID_COUNTY_20)) = 5
)
,
ct_towns AS (
  -- Census CT change file: old town GEOID (state + old county + town) -> new GEOID (state + planning region + town).
  SELECT old_geoid, left(new_geoid, 5) AS region
  FROM read_csv('{{raw}}/census/ct_cou_to_cousub_crosswalk.txt', delim = '|', header = false, skip = 5, auto_detect = false,
    quote = '', null_padding = true, strict_mode = false,
    columns = {'statefp': 'VARCHAR', 'old_countyfp': 'VARCHAR', 'old_county': 'VARCHAR', 'new_countyfp': 'VARCHAR', 'new_county': 'VARCHAR',
               'cousubfp': 'VARCHAR', 'old_geoid': 'VARCHAR', 'new_geoid': 'VARCHAR', 'cousub': 'VARCHAR', 'cousubns': 'VARCHAR',
               'lsad': 'VARCHAR', 'funcstat': 'VARCHAR', 'classfp': 'VARCHAR'})
  WHERE regexp_matches(old_geoid, '^09[0-9]{8}$') AND regexp_matches(new_geoid, '^09[0-9]{8}$') AND cousubfp <> '00000'
),
ct_parts AS (
  SELECT
    lpad(trim(z.GEOID_ZCTA5_20), 5, '0') AS zip5,
    left(trim(z.GEOID_COUSUB_20), 5) AS county_fips,
    t.region,
    sum(coalesce(TRY_CAST(z.AREALAND_PART AS BIGINT), 0)) AS land,
    sum(coalesce(TRY_CAST(z.AREAWATER_PART AS BIGINT), 0)) AS water
  FROM read_csv('{{raw}}/census/zcta_cousub_2020.txt', delim = '|', header = true, all_varchar = true) z
  JOIN ct_towns t ON t.old_geoid = trim(z.GEOID_COUSUB_20)
  WHERE trim(z.GEOID_COUSUB_20) LIKE '09%' AND length(trim(z.GEOID_ZCTA5_20)) = 5
  GROUP BY 1, 2, 3
),
ct_region AS (
  SELECT zip5, county_fips, region
  FROM ct_parts
  QUALIFY row_number() OVER (PARTITION BY zip5, county_fips ORDER BY land DESC, water DESC, region) = 1
)
SELECT
  p.zip5,
  p.county_fips,
  CASE WHEN p.state_fips = '09' THEN r.region ELSE p.county_fips END AS county_fips_2022,
  p.state_fips,
  m.state,
  p.county_name,
  round(coalesce(p.overlap_land_sqm::DOUBLE / nullif(p.zcta_land_sqm::DOUBLE, 0), 0), 4) AS zcta_land_area_share,
  round(coalesce(p.overlap_land_sqm::DOUBLE / nullif(p.county_land_sqm::DOUBLE, 0), 0), 4) AS county_land_area_share,
  p.overlap_land_sqm,
  row_number() OVER (PARTITION BY p.zip5 ORDER BY coalesce(p.overlap_land_sqm, 0) DESC, coalesce(p.overlap_water_sqm, 0) DESC, p.county_fips) = 1 AS is_primary_county
FROM pairs p
LEFT JOIN state_fips_map m ON m.state_fips = p.state_fips
LEFT JOIN ct_region r ON r.zip5 = p.zip5 AND r.county_fips = p.county_fips
QUALIFY row_number() OVER (PARTITION BY p.zip5, p.county_fips ORDER BY coalesce(p.overlap_land_sqm, 0) DESC) = 1
