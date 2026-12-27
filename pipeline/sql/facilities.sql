-- One row per non-hospital care facility: every Medicare/Medicaid-certified facility type CMS tracks
-- outside acute care, plus HRSA health center sites.
--
--   spine     POS iQIES file (every certified facility, by CCN) for rows still certified,
--             joined with the Care Compare listing of the same CCN where one exists.
--             IRFs and LTCHs are not in POS iQIES and come from their Care Compare listings.
--             HRSA sites have no CCN of their own: facility_id is the BPHC assigned number.
--   enriched  PECOS enrollments (NPI, legal name, chain), Post-Acute Care utilization (Medicare
--             volume, 2024), hospice census and survey stars, PECOS owners (facility_owners).
--
-- A facility that Care Compare still lists but POS marks terminated is left out: POS is the
-- certification record and the listings lag it.
WITH pos_raw AS (
  SELECT * FROM read_csv('{{raw}}/fac/pos_iqies.csv', header = true, all_varchar = true)
),
pos AS (
  SELECT
    prvdr_num AS id,
    CASE prvdr_type_id
      WHEN '20' THEN 'nursing_home'
      WHEN '3' THEN 'home_health_agency'
      WHEN '12' THEN 'hospice'
      WHEN '7' THEN 'dialysis_facility'
      WHEN '11' THEN 'ambulatory_surgery_center'
      WHEN '9' THEN 'rural_health_clinic'
      WHEN '15' THEN 'fqhc'
      WHEN '14' THEN 'community_mental_health_center'
      WHEN '10' THEN 'outpatient_rehab_facility'
      WHEN '6' THEN 'outpatient_therapy_provider'
      WHEN '5' THEN 'portable_xray_supplier'
      WHEN '4' THEN 'psychiatric_residential_treatment_facility'
      WHEN '8' THEN 'intermediate_care_facility_iid'
      WHEN '13' THEN 'organ_procurement_organization'
    END AS facility_type,
    nullif(trim(fac_name), '') AS name,
    nullif(trim(st_adr), '') AS address,
    nullif(trim(city_name), '') AS city,
    nullif(trim(state_cd), '') AS state,
    zip_cd AS zip,
    phne_num AS phone,
    CASE WHEN control_type NOT IN ('Not Available', 'Not Applicable', '') THEN control_type END AS ownership_detail,
    CASE WHEN prvdr_type_id = '7' AND mlt_fac_org_name NOT IN ('Not Available', 'Not Applicable', '') THEN mlt_fac_org_name END AS chain_name,
    CASE WHEN prvdr_type_id = '4' THEN TRY_CAST(bed_cnt AS INTEGER) ELSE TRY_CAST(crtfd_bed_cnt AS INTEGER) END AS beds,
    TRY_CAST(dlys_stn_cnt AS INTEGER) AS stations,
    TRY_CAST(oprtg_room_cnt AS INTEGER) AS operating_rooms,
    CAST(try_strptime(orgnl_prtcptn_dt, '%m/%d/%Y') AS DATE) AS certified_date,
    CAST(try_strptime(chow_dt, '%m/%d/%Y') AS DATE) AS ownership_change_date,
    CASE WHEN regexp_full_match(fips_state_cd, '\d{2}') AND regexp_full_match(fips_cnty_cd, '\d{3}') THEN fips_state_cd || fips_cnty_cd END AS county_fips,
    CASE WHEN cbsa_urbn_rrl_ind IN ('U', 'R') THEN cbsa_urbn_rrl_ind END AS rural_urban
  FROM pos_raw
  WHERE trim(pgm_trmntn_cd) = '00' AND prvdr_type_id IN ('20', '3', '12', '7', '11', '9', '15', '14', '10', '6', '5', '4', '8', '13')
),
terminated AS (
  SELECT prvdr_num AS id FROM pos_raw WHERE trim(pgm_trmntn_cd) <> '00'
),
mp AS (
  SELECT npi, tot_benes, tot_payment FROM read_parquet('{{parquet}}/medicare_provider.parquet')
  QUALIFY row_number() OVER (PARTITION BY npi ORDER BY year DESC) = 1
),
-- The ASC quality file lists a few surgery centers twice, under two NPIs. Keep the NPI that bills Medicare most.
asc_list AS (
  SELECT a."Facility ID" AS id, a."Facility Name" AS name, a."City/Town" AS city, a."State" AS state, a."ZIP Code" AS zip,
         TRY_CAST(a."NPI" AS BIGINT) AS npi
  FROM read_csv('{{raw}}/fac/asc_facility.csv', header = true, all_varchar = true) a
  LEFT JOIN mp ON mp.npi = TRY_CAST(a."NPI" AS BIGINT)
  QUALIFY row_number() OVER (PARTITION BY a."Facility ID" ORDER BY mp.tot_payment DESC NULLS LAST, a."NPI") = 1
),
cc AS (
  SELECT
    "CMS Certification Number (CCN)" AS id, 'nursing_home' AS facility_type, "Provider Name" AS name,
    "Provider Address" AS address, "City/Town" AS city, "State" AS state, "ZIP Code" AS zip, "Telephone Number" AS phone,
    "Ownership Type" AS ownership_detail, "Chain Name" AS chain_name, "Legal Business Name" AS legal_name,
    TRY_CAST("Number of Certified Beds" AS INTEGER) AS beds, CAST(NULL AS INTEGER) AS stations,
    TRY_CAST("Overall Rating" AS DOUBLE) AS star_rating,
    TRY_CAST("Average Number of Residents per Day" AS DOUBLE) AS avg_daily_census,
    TRY_CAST("Date First Approved to Provide Medicare and Medicaid Services" AS DATE) AS certified_date,
    CASE "Urban" WHEN 'Y' THEN 'U' WHEN 'N' THEN 'R' END AS rural_urban,
    TRY_CAST("Latitude" AS DOUBLE) AS latitude, TRY_CAST("Longitude" AS DOUBLE) AS longitude, CAST(NULL AS BIGINT) AS npi
  FROM read_csv('{{raw}}/fac/nh_provider_info.csv', header = true, all_varchar = true)
  UNION ALL
  SELECT
    "CMS Certification Number (CCN)", 'home_health_agency', "Provider Name", "Address", "City/Town", "State", "ZIP Code", "Telephone Number",
    "Type of Ownership", NULL, NULL, NULL, NULL,
    TRY_CAST("Quality of patient care star rating" AS DOUBLE), NULL,
    CAST(try_strptime("Certification Date", '%m/%d/%Y') AS DATE), NULL, NULL, NULL, NULL
  FROM read_csv('{{raw}}/fac/hh_provider.csv', header = true, all_varchar = true)
  UNION ALL
  SELECT
    "CMS Certification Number (CCN)", 'hospice', "Facility Name",
    concat_ws(' ', nullif("Address Line 1", '-'), nullif("Address Line 2", '-')), "City/Town", "State", "ZIP Code", "Telephone Number",
    "Ownership Type", NULL, NULL, NULL, NULL, NULL, NULL,
    CAST(try_strptime("Certification Date", '%m/%d/%Y') AS DATE), NULL, NULL, NULL, NULL
  FROM read_csv('{{raw}}/fac/hospice_general.csv', header = true, all_varchar = true)
  UNION ALL
  SELECT
    "CMS Certification Number (CCN)", 'dialysis_facility', "Facility Name",
    concat_ws(' ', nullif("Address Line 1", '-'), nullif("Address Line 2", '-')), "City/Town", "State", "ZIP Code", "Telephone Number",
    "Profit or Non-Profit",
    CASE WHEN "Chain Owned" = 'Yes' AND "Chain Organization" NOT IN ('Independent', 'Other') THEN "Chain Organization" END,
    NULL, NULL, TRY_CAST("# of Dialysis Stations" AS INTEGER),
    TRY_CAST("Five Star" AS DOUBLE), NULL,
    CAST(try_strptime("Certification Date", '%m/%d/%Y') AS DATE), NULL, NULL, NULL, NULL
  FROM read_csv('{{raw}}/fac/dialysis_facility.csv', header = true, all_varchar = true)
  UNION ALL
  SELECT id, 'ambulatory_surgery_center', name, NULL, city, state, zip, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, npi
  FROM asc_list
  UNION ALL
  SELECT
    "CMS Certification Number (CCN)", 'inpatient_rehab_facility', "Provider Name",
    concat_ws(' ', nullif("Address Line 1", '-'), nullif("Address Line 2", '-')), "City/Town", "State", "ZIP Code", "Telephone Number",
    "Ownership Type", NULL, NULL, NULL, NULL, NULL, NULL,
    CAST(try_strptime("Certification Date", '%m/%d/%Y') AS DATE), NULL, NULL, NULL, NULL
  FROM read_csv('{{raw}}/fac/irf_general.csv', header = true, all_varchar = true)
  UNION ALL
  SELECT
    "CMS Certification Number (CCN)", 'long_term_care_hospital', "Provider Name",
    concat_ws(' ', nullif("Address Line 1", '-'), nullif("Address Line 2", '-')), "City/Town", "State", "ZIP Code", "Telephone Number",
    "Ownership Type", NULL, NULL, TRY_CAST("Total Number of Beds" AS INTEGER), NULL, NULL, NULL,
    CAST(try_strptime("Certification Date", '%m/%d/%Y') AS DATE), NULL, NULL, NULL, NULL
  FROM read_csv('{{raw}}/fac/ltch_general.csv', header = true, all_varchar = true)
),
-- PECOS enrollment per CCN: the NPI, the legal entity and (nursing homes) the chain affiliation.
enr_all AS (
  SELECT 'nursing_home' AS facility_type, "ENROLLMENT ID" AS enrollment_id, "CCN" AS ccn, "NPI" AS npi, "ORGANIZATION NAME" AS legal_name,
         "PROPRIETARY NONPROFIT" AS pn, "AFFILIATION ENTITY NAME" AS affiliation
  FROM read_csv('{{raw}}/fac/snf_enrollments.csv', header = true, all_varchar = true)
  UNION ALL
  SELECT 'home_health_agency', "ENROLLMENT ID", "CCN", "NPI", "ORGANIZATION NAME", "PROPRIETARY_NONPROFIT", NULL
  FROM read_csv('{{raw}}/fac/hha_enrollments.csv', header = true, all_varchar = true, encoding = 'windows-1252')
  UNION ALL
  SELECT 'hospice', "ENROLLMENT ID", "CCN", "NPI", "ORGANIZATION NAME", "PROPRIETARY_NONPROFIT", NULL
  FROM read_csv('{{raw}}/fac/hospice_enrollments.csv', header = true, all_varchar = true, encoding = 'windows-1252')
  UNION ALL
  SELECT 'fqhc', "ENROLLMENT ID", "CCN", "NPI", "ORGANIZATION NAME", "PROPRIETARY_NONPROFIT", NULL
  FROM read_csv('{{raw}}/fac/fqhc_enrollments.csv', header = true, all_varchar = true, encoding = 'windows-1252')
  UNION ALL
  SELECT 'rural_health_clinic', "ENROLLMENT ID", "CCN", "NPI", "ORGANIZATION NAME", "PROPRIETARY_NONPROFIT", NULL
  FROM read_csv('{{raw}}/fac/rhc_enrollments.csv', header = true, all_varchar = true, encoding = 'windows-1252')
),
enr AS (
  SELECT facility_type, lpad(ccn, 6, '0') AS id, TRY_CAST(npi AS BIGINT) AS npi, nullif(trim(legal_name), '') AS legal_name,
         nullif(pn, '') AS pn, nullif(trim(affiliation), '') AS affiliation
  FROM enr_all
  WHERE length(ccn) BETWEEN 1 AND 6
  QUALIFY row_number() OVER (PARTITION BY facility_type, lpad(ccn, 6, '0') ORDER BY enrollment_id) = 1
),
-- Medicare fee-for-service volume per provider, 2024. '*' marks a suppressed figure.
pac AS (
  SELECT
    PRVDR_ID AS id,
    CASE SRVC_CTGRY WHEN 'SNF' THEN 'nursing_home' WHEN 'HH' THEN 'home_health_agency' WHEN 'HOS' THEN 'hospice'
                    WHEN 'IRF' THEN 'inpatient_rehab_facility' WHEN 'LTC' THEN 'long_term_care_hospital' END AS facility_type,
    TRY_CAST(BENE_DSTNCT_CNT AS INTEGER) AS medicare_patients,
    TRY_CAST(TOT_SRVC_DAYS AS INTEGER) AS medicare_service_days,
    TRY_CAST(TOT_MDCR_PYMT_AMT AS DOUBLE) AS medicare_payment
  FROM read_csv(['{{raw}}/fac/pac_snf.csv', '{{raw}}/fac/pac_hh.csv', '{{raw}}/fac/pac_hospice.csv', '{{raw}}/fac/pac_irf.csv', '{{raw}}/fac/pac_ltch.csv'],
                header = true, all_varchar = true, union_by_name = true)
  WHERE SMRY_CTGRY = 'PROVIDER'
),
hospice_census AS (
  SELECT "CMS Certification Number (CCN)" AS id, TRY_CAST(replace("Score", ',', '') AS DOUBLE) AS avg_daily_census
  FROM read_csv('{{raw}}/fac/hospice_provider.csv', header = true, all_varchar = true)
  WHERE "Measure Code" = 'Average_Daily_Census'
),
hospice_star AS (
  SELECT "CMS Certification Number (CCN)" AS id, TRY_CAST(trim("Star Rating") AS DOUBLE) AS star_rating
  FROM read_csv('{{raw}}/fac/hospice_cahps.csv', header = true, all_varchar = true)
  WHERE "Measure Code" = 'SUMMARY_STAR_RATING'
),
own AS (
  SELECT
    facility_id AS id,
    CAST(count(*) AS INTEGER) AS owner_count,
    CASE WHEN bool_or(facility_type<>'ambulatory_surgery_center') THEN coalesce(bool_or(is_private_equity), false) END AS has_private_equity_owner,
    CASE WHEN bool_or(facility_type<>'ambulatory_surgery_center') THEN coalesce(bool_or(is_reit), false) END AS has_reit_owner,
    max(owner_name) FILTER (WHERE role='OWNER/LICENSEE') AS licensee,
    -- Largest party that actually holds equity; officers and directors report 0%.
    arg_max(owner_name, pct_ownership ORDER BY owner_name) FILTER (WHERE pct_ownership > 0) AS top_owner
  FROM read_parquet('{{parquet}}/facility_owners.parquet')
  GROUP BY 1
),
hospital_ccns AS (
  SELECT ccn, npi FROM read_parquet('{{parquet}}/hospitals.parquet')
),
spine AS (
  SELECT
    coalesce(pos.id, cc.id) AS id,
    coalesce(pos.facility_type, cc.facility_type) AS facility_type,
    coalesce(nullif(trim(cc.name), ''), pos.name) AS name,
    coalesce(nullif(trim(cc.address), ''), pos.address) AS address,
    coalesce(nullif(trim(cc.city), ''), pos.city) AS city,
    coalesce(nullif(trim(cc.state), ''), pos.state) AS state,
    coalesce(nullif(trim(cc.zip), ''), pos.zip) AS zip,
    coalesce(nullif(trim(cc.phone), ''), pos.phone) AS phone,
    coalesce(nullif(nullif(trim(cc.ownership_detail), ''), '-'), pos.ownership_detail) AS ownership_detail,
    coalesce(nullif(trim(cc.chain_name), ''), pos.chain_name) AS chain_name,
    nullif(trim(cc.legal_name), '') AS legal_name,
    coalesce(cc.beds, pos.beds) AS beds,
    coalesce(cc.stations, pos.stations) AS stations,
    pos.operating_rooms,
    cc.star_rating,
    cc.avg_daily_census,
    coalesce(pos.certified_date, cc.certified_date) AS certified_date,
    pos.ownership_change_date,
    pos.county_fips,
    coalesce(pos.rural_urban, cc.rural_urban) AS rural_urban,
    cc.latitude, cc.longitude, cc.npi,
    CASE WHEN cc.id IS NOT NULL THEN 'cms_care_compare' ELSE 'cms_pos' END AS source
  FROM pos
  FULL OUTER JOIN cc ON cc.id = pos.id
  WHERE pos.id IS NOT NULL OR cc.id NOT IN (SELECT id FROM terminated)
),
cms AS (
  SELECT
    s.id AS facility_id,
    s.facility_type,
    CAST(NULL AS VARCHAR) AS fqhc_facility_id,
    -- IRFs and LTCHs are hospitals or hospital units. A unit's CCN swaps the parent's third digit: T for 0, R for 1.
    CASE WHEN s.facility_type IN ('inpatient_rehab_facility', 'long_term_care_hospital') THEN
      CASE substr(s.id, 3, 1)
        WHEN 'T' THEN (SELECT ccn FROM hospital_ccns WHERE ccn = substr(s.id, 1, 2) || '0' || substr(s.id, 4))
        WHEN 'R' THEN (SELECT ccn FROM hospital_ccns WHERE ccn = substr(s.id, 1, 2) || '1' || substr(s.id, 4))
        ELSE (SELECT ccn FROM hospital_ccns WHERE ccn = s.id)
      END
    END AS hospital_ccn,
    -- An IRF or LTCH that has its own row in hospitals (every freestanding one, and most units) takes that row's NPI.
    coalesce(s.npi, enr.npi, CASE WHEN s.facility_type IN ('inpatient_rehab_facility', 'long_term_care_hospital')
                                  THEN (SELECT npi FROM hospital_ccns WHERE ccn = s.id) END) AS npi,
    s.name,
    coalesce(s.legal_name, enr.legal_name) AS legal_name,
    s.address, s.city, s.state, s.zip, s.county_fips, s.phone,
    s.ownership_detail,
    enr.pn,
    coalesce(s.chain_name, CASE WHEN s.facility_type = 'nursing_home' THEN enr.affiliation END) AS chain_name,
    s.beds, s.stations, s.operating_rooms,
    coalesce(s.star_rating, hospice_star.star_rating) AS star_rating,
    coalesce(s.avg_daily_census, hospice_census.avg_daily_census) AS avg_daily_census,
    s.certified_date, s.ownership_change_date, s.rural_urban, s.latitude, s.longitude, s.source
  FROM spine s
  LEFT JOIN enr ON enr.id = s.id AND enr.facility_type = s.facility_type
  LEFT JOIN hospice_census ON hospice_census.id = s.id AND s.facility_type = 'hospice'
  LEFT JOIN hospice_star ON hospice_star.id = s.id AND s.facility_type = 'hospice'
),
hrsa AS (
  SELECT
    "BPHC Assigned Number" AS facility_id,
    'health_center_site' AS facility_type,
    -- The site's Medicare billing number, kept only when it is a certified FQHC in POS: the facility_id of its fqhc row.
    (SELECT id FROM pos WHERE pos.facility_type = 'fqhc'
       AND pos.id = lpad(regexp_replace("FQHC Site Medicare Billing Number", '[^0-9A-Za-z]', '', 'g'), 6, '0')) AS fqhc_facility_id,
    CAST(NULL AS VARCHAR) AS hospital_ccn,
    CASE WHEN regexp_full_match("FQHC Site NPI Number", '[12]\d{9}') THEN CAST("FQHC Site NPI Number" AS BIGINT) END AS npi,
    "Site Name" AS name,
    CAST(NULL AS VARCHAR) AS legal_name,
    "Site Address" AS address, "Site City" AS city, "Site State Abbreviation" AS state, "Site Postal Code" AS zip,
    CASE WHEN regexp_full_match("State and County Federal Information Processing Standard Code", '\d{5}')
         THEN "State and County Federal Information Processing Standard Code" END AS county_fips,
    "Site Telephone Number" AS phone,
    nullif(nullif(trim("Grantee Organization Type Description"), ''), 'NA') AS ownership_detail,
    CAST(NULL AS VARCHAR) AS pn,
    nullif(trim("Health Center Name"), '') AS chain_name,
    CAST(NULL AS INTEGER) AS beds, CAST(NULL AS INTEGER) AS stations, CAST(NULL AS INTEGER) AS operating_rooms,
    CAST(NULL AS DOUBLE) AS star_rating, CAST(NULL AS DOUBLE) AS avg_daily_census,
    CAST(try_strptime("Site Added to Scope this Date", '%m/%d/%Y') AS DATE) AS certified_date,
    CAST(NULL AS DATE) AS ownership_change_date,
    CAST(NULL AS VARCHAR) AS rural_urban,
    TRY_CAST("Geocoding Artifact Address Primary Y Coordinate" AS DOUBLE) AS latitude,
    TRY_CAST("Geocoding Artifact Address Primary X Coordinate" AS DOUBLE) AS longitude,
    'hrsa' AS source
  FROM read_csv('{{raw}}/fac/hrsa_sites.csv', header = true, all_varchar = true, null_padding = true)
  WHERE "Site Status Description" = 'Active' AND nullif(trim("BPHC Assigned Number"), '') IS NOT NULL
),
allrows AS (
  SELECT * FROM cms
  UNION ALL
  SELECT * FROM hrsa
)
SELECT
  f.facility_id,
  f.facility_type,
  f.hospital_ccn,
  f.fqhc_facility_id,
  CASE WHEN valid_npi(f.npi) THEN f.npi END AS npi,
  upper(trim(f.name)) AS name,
  upper(coalesce(f.legal_name, own.licensee)) AS legal_name,
  nullif(upper(trim(f.address)), '') AS address,
  upper(trim(f.city)) AS city,
  CASE WHEN regexp_full_match(upper(trim(f.state)), '[A-Z]{2}') THEN upper(trim(f.state)) END AS state,
  CASE WHEN length(regexp_replace(f.zip, '\D', '', 'g')) >= 5 THEN left(regexp_replace(f.zip, '\D', '', 'g'), 5)
       WHEN length(regexp_replace(f.zip, '\D', '', 'g')) BETWEEN 3 AND 4 THEN lpad(regexp_replace(f.zip, '\D', '', 'g'), 5, '0') END AS zip5,
  -- Connecticut swapped its counties for planning regions in 2022 and the source still mixes both: old codes become the ZIP's region.
  CASE WHEN f.county_fips BETWEEN '09001' AND '09015' THEN coalesce(ct.county_fips_2022, f.county_fips) ELSE f.county_fips END AS county_fips,
  CASE WHEN length(regexp_replace(f.phone, '\D', '', 'g')) = 10 THEN regexp_replace(f.phone, '\D', '', 'g') END AS phone,
  -- One vocabulary across fourteen publishers' wordings. Government is tested first, so a
  -- "combination government and non-profit" operator counts as government.
  /* ownership:start */ CASE
    WHEN f.ownership_detail IS NULL THEN CASE f.pn WHEN 'P' THEN 'for_profit' WHEN 'N' THEN 'non_profit' END
    -- HRSA describes the grantee's legal form, in its own words ("Corporate Entity, Federal Tax Exempt").
    WHEN f.source = 'hrsa' THEN CASE WHEN f.ownership_detail LIKE '%Government%' THEN 'government'
                                     WHEN f.ownership_detail = 'Corporate Entity, Federal Tax Exempt' THEN 'non_profit'
                                     ELSE 'other' END
    WHEN regexp_matches(lower(f.ownership_detail), 'gov|state|county|city|federal|local|public|district|tribal') THEN 'government'
    WHEN regexp_matches(lower(f.ownership_detail), 'non[- ]?profit|not for profit|church|religious|voluntary|tax exempt') THEN 'non_profit'
    WHEN regexp_matches(lower(f.ownership_detail), 'profit|proprietary|corporation|limited liability|individual|partnership|physician') THEN 'for_profit'
    WHEN f.pn = 'P' THEN 'for_profit'
    WHEN f.pn = 'N' THEN 'non_profit'
    ELSE 'other'
  END /* ownership:end */ AS ownership_type,
  f.ownership_detail,
  upper(f.chain_name) AS chain_name,
  f.beds,
  -- A handful of counts are typing errors in the source (5,112 operating rooms, 254 stations); those become NULL.
  CASE WHEN f.stations <= 150 THEN f.stations END AS stations,
  CASE WHEN f.operating_rooms <= 100 THEN f.operating_rooms END AS operating_rooms,
  f.star_rating,
  f.avg_daily_census,
  coalesce(pac.medicare_patients, CASE WHEN f.facility_type = 'ambulatory_surgery_center' THEN mp.tot_benes END) AS medicare_patients,
  pac.medicare_service_days,
  coalesce(pac.medicare_payment, CASE WHEN f.facility_type = 'ambulatory_surgery_center' THEN mp.tot_payment END) AS medicare_payment,
  f.certified_date,
  f.ownership_change_date,
  f.rural_urban,
  f.latitude,
  f.longitude,
  own.owner_count,
  own.has_private_equity_owner,
  own.has_reit_owner,
  own.top_owner,
  f.source
FROM allrows f
-- The utilization file reports a hospital's rehabilitation unit under the hospital's own CCN.
LEFT JOIN pac ON pac.facility_type = f.facility_type
  AND pac.id = CASE WHEN f.facility_type = 'inpatient_rehab_facility' AND substr(f.facility_id, 3, 1) = 'T' THEN substr(f.facility_id, 1, 2) || '0' || substr(f.facility_id, 4)
                    WHEN f.facility_type = 'inpatient_rehab_facility' AND substr(f.facility_id, 3, 1) = 'R' THEN substr(f.facility_id, 1, 2) || '1' || substr(f.facility_id, 4)
                    ELSE f.facility_id END
LEFT JOIN mp ON mp.npi = f.npi AND f.facility_type = 'ambulatory_surgery_center'
LEFT JOIN own ON own.id = f.facility_id
LEFT JOIN read_parquet('{{parquet}}/zip_county_crosswalk.parquet') ct ON ct.zip5 = CASE WHEN length(regexp_replace(f.zip, '\D', '', 'g')) >= 5 THEN left(regexp_replace(f.zip, '\D', '', 'g'), 5) ELSE lpad(regexp_replace(f.zip, '\D', '', 'g'), 5, '0') END AND ct.state = 'CT' AND ct.is_primary_county
