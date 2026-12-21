-- Owners and managing parties of non-hospital facilities, one row per party, role and facility.
-- PECOS "All Owners" files for five provider types (same shape as Hospital All Owners), keyed to a
-- facility through the enrollment's CCN. Nursing homes that have no PECOS owner record (mostly
-- Medicaid-only facilities, which do not enroll in Medicare) are filled from the Care Compare
-- nursing home Ownership file, which has no investor flags.
-- The September 2026 PECOS files are Windows-1252; the November ones are UTF-8.
WITH enr AS (
  SELECT 'nursing_home' AS facility_type, "ENROLLMENT ID" AS enrollment_id, "CCN" AS ccn
  FROM read_csv('{{raw}}/fac/snf_enrollments.csv', header = true, all_varchar = true)
  UNION ALL
  SELECT 'home_health_agency', "ENROLLMENT ID", "CCN"
  FROM read_csv('{{raw}}/fac/hha_enrollments.csv', header = true, all_varchar = true, encoding = 'windows-1252')
  UNION ALL
  SELECT 'hospice', "ENROLLMENT ID", "CCN"
  FROM read_csv('{{raw}}/fac/hospice_enrollments.csv', header = true, all_varchar = true, encoding = 'windows-1252')
  UNION ALL
  SELECT 'fqhc', "ENROLLMENT ID", "CCN"
  FROM read_csv('{{raw}}/fac/fqhc_enrollments.csv', header = true, all_varchar = true, encoding = 'windows-1252')
  UNION ALL
  SELECT 'rural_health_clinic', "ENROLLMENT ID", "CCN"
  FROM read_csv('{{raw}}/fac/rhc_enrollments.csv', header = true, all_varchar = true, encoding = 'windows-1252')
),
own AS (
  SELECT * FROM read_csv('{{raw}}/fac/snf_owners.csv', header = true, all_varchar = true)
  UNION ALL BY NAME
  SELECT * FROM read_csv('{{raw}}/fac/hha_owners.csv', header = true, all_varchar = true, encoding = 'windows-1252')
  UNION ALL BY NAME
  SELECT * FROM read_csv('{{raw}}/fac/hospice_owners.csv', header = true, all_varchar = true, encoding = 'windows-1252')
  UNION ALL BY NAME
  SELECT * FROM read_csv('{{raw}}/fac/fqhc_owners.csv', header = true, all_varchar = true, encoding = 'windows-1252')
  UNION ALL BY NAME
  SELECT * FROM read_csv('{{raw}}/fac/rhc_owners.csv', header = true, all_varchar = true, encoding = 'windows-1252')
),
-- Facilities that are certified today: the same universe facilities.sql builds for these types.
-- The type is part of the match: a PECOS enrollment whose CCN belongs to another kind of facility is a typing error.
active AS (
  SELECT prvdr_num AS facility_id,
         CASE prvdr_type_id WHEN '20' THEN 'nursing_home' WHEN '3' THEN 'home_health_agency' WHEN '12' THEN 'hospice'
                            WHEN '15' THEN 'fqhc' WHEN '9' THEN 'rural_health_clinic' END AS facility_type
  FROM read_csv('{{raw}}/fac/pos_iqies.csv', header = true, all_varchar = true)
  WHERE trim(pgm_trmntn_cd) = '00' AND prvdr_type_id IN ('3', '9', '12', '15', '20')
  UNION
  SELECT "CMS Certification Number (CCN)", 'nursing_home' FROM read_csv('{{raw}}/fac/nh_provider_info.csv', header = true, all_varchar = true)
),
pecos AS (
  SELECT
    lpad(enr.ccn, 6, '0') AS facility_id,
    enr.facility_type,
    coalesce(nullif(trim(o."ORGANIZATION NAME - OWNER"), ''),
             nullif(trim(concat_ws(' ', o."FIRST NAME - OWNER", o."LAST NAME - OWNER")), ''), 'UNKNOWN') AS owner_name,
    nullif(o."TYPE - OWNER", '') AS owner_type,
    nullif(o."ASSOCIATE ID - OWNER", '') AS owner_associate_id,
    o."ROLE CODE - OWNER" AS role_code,
    nullif(o."ROLE TEXT - OWNER", '') AS role,
    nullif(trim(o."TITLE - OWNER"), '') AS title,
    CAST(coalesce(try_strptime(o."ASSOCIATION DATE - OWNER", '%m/%d/%Y'),
                  try_strptime(o."ASSOCIATION DATE - OWNER", '%Y-%m-%d')) AS DATE) AS association_date,
    TRY_CAST(o."PERCENTAGE OWNERSHIP" AS DOUBLE) AS pct_ownership,
    o."PRIVATE EQUITY COMPANY - OWNER" = 'Y' AS is_private_equity,
    o."REIT - OWNER" = 'Y' AS is_reit,
    o."HOLDING COMPANY - OWNER" = 'Y' AS is_holding_company,
    o."MANAGEMENT SERVICES COMPANY - OWNER" = 'Y' AS is_management_company,
    o."CHAIN HOME OFFICE - OWNER" = 'Y' AS is_chain_home_office,
    o."FOR PROFIT - OWNER" = 'Y' AS is_for_profit,
    'pecos' AS source
  FROM own o
  JOIN enr ON enr.enrollment_id = o."ENROLLMENT ID"
  WHERE length(enr.ccn) BETWEEN 1 AND 6
),
care_compare AS (
  SELECT
    "CMS Certification Number (CCN)" AS facility_id,
    'nursing_home' AS facility_type,
    -- Published as "LAST, FIRST" for people; PECOS order is FIRST LAST.
    CASE WHEN "Owner Type" = 'Individual' AND "Owner Name" LIKE '%, %'
         THEN trim(split_part("Owner Name", ', ', 2) || ' ' || split_part("Owner Name", ', ', 1))
         ELSE coalesce(nullif(trim("Owner Name"), ''), 'UNKNOWN') END AS owner_name,
    CASE "Owner Type" WHEN 'Individual' THEN 'I' WHEN 'Organization' THEN 'O' END AS owner_type,
    CAST(NULL AS VARCHAR) AS owner_associate_id,
    CAST(NULL AS VARCHAR) AS role_code,
    nullif("Role played by Owner or Manager in Facility", '') AS role,
    CAST(NULL AS VARCHAR) AS title,
    CAST(try_strptime(replace("Association Date", 'since ', ''), '%m/%d/%Y') AS DATE) AS association_date,
    TRY_CAST(replace("Ownership Percentage", '%', '') AS DOUBLE) AS pct_ownership,
    CAST(NULL AS BOOLEAN) AS is_private_equity,
    CAST(NULL AS BOOLEAN) AS is_reit,
    CAST(NULL AS BOOLEAN) AS is_holding_company,
    CAST(NULL AS BOOLEAN) AS is_management_company,
    CAST(NULL AS BOOLEAN) AS is_chain_home_office,
    CAST(NULL AS BOOLEAN) AS is_for_profit,
    'care_compare' AS source
  FROM read_csv('{{raw}}/fac/nh_ownership.csv', header = true, all_varchar = true)
  WHERE "CMS Certification Number (CCN)" NOT IN (SELECT facility_id FROM pecos WHERE facility_type = 'nursing_home')
    AND nullif(trim("Owner Name"), '') IS NOT NULL
),
florida AS (
  SELECT p.prvdr_num AS facility_id, a.id AS license_id, a.licensee, a.owners
  FROM read_csv('{{raw}}/fac/pos_iqies.csv', header=true, all_varchar=true) p
  JOIN read_json('{{raw}}/florida_asc.json', columns={id:'VARCHAR',name:'VARCHAR',street:'VARCHAR',zip:'VARCHAR',
    phone:'VARCHAR',licensee:'VARCHAR',owners:'STRUCT(Name VARCHAR, PctOwnership DOUBLE)[]'}) a ON left(a.zip,5)=left(p.zip_cd,5)
  WHERE p.state_cd='FL' AND p.prvdr_type_id='11' AND trim(p.pgm_trmntn_cd)='00'
    AND (coalesce((regexp_replace(upper(a.name),'[^A-Z0-9]','','g')=regexp_replace(upper(p.fac_name),'[^A-Z0-9]','','g'))::INT,0)
       + coalesce((regexp_replace(upper(a.street),'[^A-Z0-9]','','g')=regexp_replace(upper(p.st_adr),'[^A-Z0-9]','','g'))::INT,0)
       + coalesce((regexp_replace(a.phone,'\D','','g')=p.phne_num AND length(p.phne_num)=10 AND p.phne_num<>'0000000000')::INT,0)) >= 2
  QUALIFY count(*) OVER (PARTITION BY p.prvdr_num)=1 AND count(*) OVER (PARTITION BY a.id)=1
),
parties AS (
  SELECT facility_id, license_id, trim(licensee) AS party, 'OWNER/LICENSEE' AS capacity, NULL::DOUBLE AS pct FROM florida
  UNION ALL
  SELECT DISTINCT facility_id, license_id, trim(o.Name), 'LICENSEE OWNERSHIP INTEREST', o.PctOwnership
  FROM florida, unnest(owners) t(o) WHERE o.PctOwnership > 0 AND o.PctOwnership <= 100
),
unioned AS (
  SELECT * FROM pecos WHERE (facility_id, facility_type) IN (SELECT facility_id, facility_type FROM active)
  UNION ALL
  SELECT * FROM care_compare
  UNION ALL
  SELECT facility_id, 'ambulatory_surgery_center', party, NULL, NULL, NULL, capacity, NULL, NULL, pct,
    NULL, NULL, NULL, NULL, NULL, NULL, 'https://quality.healthfinder.fl.gov/Facility-Provider/Profile/?LID=' || license_id
  FROM parties WHERE party <> ''
  QUALIFY pct IS NULL OR sum(pct) OVER (PARTITION BY facility_id) <= 100
)
SELECT
  row_number() OVER (ORDER BY facility_id, owner_name, role_code, role, owner_associate_id, association_date) AS id,
  facility_id, facility_type, owner_name, owner_type, owner_associate_id, role, title, association_date, pct_ownership,
  is_private_equity, is_reit, is_holding_company, is_management_company, is_chain_home_office, is_for_profit, source
FROM unioned
