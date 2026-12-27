-- Provider of Services File, Clinical Laboratories: every laboratory holding an active CLIA
-- certificate, from hospital and reference labs to the test bench in a physician's office.
-- One row per CLIA number. Terminated certificates (more than half the file) are left out.
-- Lab type codes are the "type of laboratory" list on the CLIA application (form CMS-116).
SELECT
  trim(PRVDR_NUM) AS clia_number,
  trim(FAC_NAME) AS name,
  nullif(trim(ADDTNL_FAC_NAME), '') AS name2,
  CASE trim(GNRL_FAC_TYPE_CD)
    WHEN '01' THEN 'ambulance' WHEN '02' THEN 'ambulatory_surgery_center' WHEN '03' THEN 'ancillary_test_site'
    WHEN '04' THEN 'assisted_living' WHEN '05' THEN 'blood_bank' WHEN '06' THEN 'community_clinic'
    WHEN '07' THEN 'outpatient_rehab' WHEN '08' THEN 'dialysis' WHEN '09' THEN 'fqhc' WHEN '10' THEN 'health_fair'
    WHEN '11' THEN 'hmo' WHEN '12' THEN 'home_health' WHEN '13' THEN 'hospice' WHEN '14' THEN 'hospital'
    WHEN '15' THEN 'independent' WHEN '16' THEN 'industrial' WHEN '17' THEN 'insurance'
    WHEN '18' THEN 'intermediate_care_facility' WHEN '19' THEN 'mobile' WHEN '20' THEN 'pharmacy'
    WHEN '21' THEN 'physician_office' WHEN '22' THEN 'other_practitioner' WHEN '23' THEN 'prison'
    WHEN '24' THEN 'public_health' WHEN '25' THEN 'rural_health_clinic' WHEN '26' THEN 'school'
    WHEN '27' THEN 'nursing_facility' WHEN '28' THEN 'tissue_bank' WHEN '29' THEN 'other'
  END AS lab_type,
  CASE trim(CRTFCT_TYPE_CD)
    WHEN '1' THEN 'compliance' WHEN '2' THEN 'waiver' WHEN '3' THEN 'accreditation'
    WHEN '4' THEN 'provider_performed_microscopy' WHEN '9' THEN 'registration'
  END AS certificate_type,
  CAST(try_strptime(CRTFCT_EFCTV_DT, '%Y%m%d') AS DATE) AS certificate_effective_date,
  CAST(try_strptime(TRMNTN_EXPRTN_DT, '%Y%m%d') AS DATE) AS certificate_expiration_date,
  CAST(try_strptime(ORGNL_PRTCPTN_DT, '%Y%m%d') AS DATE) AS first_certified_date,
  nullif(trim(ST_ADR), '') AS address1,
  nullif(trim(ADDTNL_ST_ADR), '') AS address2,
  nullif(trim(CITY_NAME), '') AS city,
  CASE WHEN length(trim(STATE_CD)) = 2 THEN upper(trim(STATE_CD)) END AS state,
  CASE WHEN length(trim(ZIP_CD)) >= 5 THEN left(trim(ZIP_CD), 5) END AS zip5,
  -- Connecticut swapped its counties for planning regions in 2022; the source still has the old codes, so use the ZIP's region.
  coalesce(CASE WHEN trim(FIPS_STATE_CD) = '09' THEN ct.county_fips_2022 END, CASE WHEN length(trim(FIPS_STATE_CD)) = 2 AND length(trim(FIPS_CNTY_CD)) = 3 THEN trim(FIPS_STATE_CD) || trim(FIPS_CNTY_CD) END) AS county_fips,
  nullif(regexp_replace(trim(PHNE_NUM), '[^0-9]', '', 'g'), '') AS phone,
  TRY_CAST(FORM_116_TEST_VOL_CNT AS BIGINT) AS annual_test_volume,
  TRY_CAST(WVD_TEST_VOL_CNT AS BIGINT) AS waived_test_volume,
  -- Accrediting organizations CMS confirmed for the lab, comma-separated. NULL when none.
  nullif(concat_ws(', ',
    CASE WHEN CAP_ACRDTD_Y_MATCH_SW = 'Y' THEN 'CAP' END,
    CASE WHEN COLA_ACRDTD_Y_MATCH_SW = 'Y' THEN 'COLA' END,
    CASE WHEN JCAHO_ACRDTD_Y_MATCH_SW = 'Y' THEN 'Joint Commission' END,
    CASE WHEN AABB_ACRDTD_Y_MATCH_SW = 'Y' THEN 'AABB' END,
    CASE WHEN A2LA_ACRDTD_Y_MATCH_SW = 'Y' THEN 'A2LA' END,
    CASE WHEN ASHI_ACRDTD_Y_MATCH_SW = 'Y' THEN 'ASHI' END,
    CASE WHEN AOA_ACRDTD_Y_MATCH_SW = 'Y' THEN 'AOA' END
  ), '') AS accredited_by
FROM read_csv('{{raw}}/clia_labs.csv', header = true, all_varchar = true)
LEFT JOIN read_parquet('{{parquet}}/zip_county_crosswalk.parquet') ct ON ct.zip5 = left(trim(ZIP_CD), 5) AND ct.state = 'CT' AND ct.is_primary_county
WHERE trim(PGM_TRMNTN_CD) = '00'
