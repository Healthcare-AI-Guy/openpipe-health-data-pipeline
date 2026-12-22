-- One row per hospital CCN: PECOS enrollment (identity, type flags) + latest cost report (size, financials) + owners.
-- About a third of the CCNs are not hospitals but units certified inside one, under their own CCN. The third
-- character names the kind of unit (CMS codebook for PRVDR_NUM: https://bluebutton.cms.gov/resources/variables/prvdr_num).
-- unit_type is NULL for a hospital, so count hospitals with WHERE unit_type IS NULL.
WITH enrollments AS (
  SELECT * FROM read_csv('{{raw}}/hospital_enrollments.csv', header = true, all_varchar = true)
  WHERE length("CCN") BETWEEN 1 AND 6
),
enr AS (
  SELECT * FROM enrollments
  QUALIFY row_number() OVER (PARTITION BY lpad("CCN", 6, '0') ORDER BY "ENROLLMENT ID") = 1
),
cost AS (
  SELECT *, lpad("Provider CCN", 6, '0') AS ccn
  FROM read_csv('{{raw}}/hospital_cost_report.csv', header = true, all_varchar = true)
  WHERE length("Provider CCN") BETWEEN 1 AND 6
  QUALIFY row_number() OVER (PARTITION BY lpad("Provider CCN", 6, '0')
    ORDER BY try_strptime("Fiscal Year End Date", '%m/%d/%Y') DESC NULLS LAST) = 1
),
own AS (
  SELECT
    e.ccn,
    CAST(count(*) AS INTEGER) AS owner_count,
    bool_or("PRIVATE EQUITY COMPANY - OWNER" = 'Y') AS has_pe,
    -- Largest party that actually holds equity; use the CMS owner ID to break equal stakes.
    arg_max(
      coalesce(nullif("ORGANIZATION NAME - OWNER", ''), nullif(trim(concat_ws(' ', "FIRST NAME - OWNER", "LAST NAME - OWNER")), ''), 'UNKNOWN'),
      TRY_CAST("PERCENTAGE OWNERSHIP" AS DOUBLE) ORDER BY "ASSOCIATE ID - OWNER", "ROLE CODE - OWNER", "ENROLLMENT ID", o
    ) FILTER (WHERE TRY_CAST("PERCENTAGE OWNERSHIP" AS DOUBLE) > 0) AS top_owner
  FROM read_csv('{{raw}}/hospital_owners.csv', header = true, all_varchar = true) o
  JOIN (
    SELECT "ENROLLMENT ID", lpad("CCN", 6, '0') AS ccn FROM enrollments
    QUALIFY row_number() OVER (PARTITION BY "ENROLLMENT ID" ORDER BY "CCN") = 1
  ) e USING ("ENROLLMENT ID")
  GROUP BY 1
)
SELECT
  coalesce(lpad(enr."CCN", 6, '0'), cost.ccn) AS ccn,
  TRY_CAST(enr."NPI" AS BIGINT) AS npi,
  coalesce(nullif(enr."DOING BUSINESS AS NAME", ''), nullif(enr."ORGANIZATION NAME", ''), cost."Hospital Name") AS name,
  nullif(enr."ORGANIZATION NAME", '') AS dba,
  coalesce(nullif(enr."ADDRESS LINE 1", ''), cost."Street Address") AS address,
  coalesce(nullif(enr."CITY", ''), cost."City") AS city,
  coalesce(nullif(enr."STATE", ''), cost."State Code") AS state,
  left(coalesce(nullif(enr."ZIP CODE", ''), cost."Zip Code"), 5) AS zip5,
  nullif(enr."ORGANIZATION TYPE STRUCTURE", '') AS org_structure,
  CASE enr."PROPRIETARY NONPROFIT" WHEN 'P' THEN 'proprietary' WHEN 'N' THEN 'non-profit' END AS ownership,
  nullif(cost."Type of Control", '') AS control_type,
  nullif(cost."CCN Facility Type", '') AS facility_type,
  enr."SUBGROUP - ACUTE CARE" = 'Y' AS is_acute_care,
  cost."CCN Facility Type" = 'CAH' AS is_critical_access,
  enr."SUBGROUP - CHILDRENS" = 'Y' AS is_childrens,
  enr."SUBGROUP - PSYCHIATRIC" = 'Y' AS is_psychiatric,
  enr."SUBGROUP - REHABILITATION" = 'Y' AS is_rehabilitation,
  enr."SUBGROUP - LONG-TERM" = 'Y' AS is_long_term,
  nullif(cost."Rural Versus Urban", '') AS rural_urban,
  CAST(TRY_CAST(cost."Number of Beds" AS DOUBLE) AS INTEGER) AS beds,
  CAST(TRY_CAST(cost."Total Discharges (V + XVIII + XIX + Unknown)" AS DOUBLE) AS INTEGER) AS discharges,
  TRY_CAST(cost."FTE - Employees on Payroll" AS DOUBLE) AS fte,
  TRY_CAST(cost."Net Patient Revenue" AS DOUBLE) AS net_patient_revenue,
  TRY_CAST(cost."Total Costs" AS DOUBLE) AS total_costs,
  TRY_CAST(cost."Net Income" AS DOUBLE) AS net_income,
  CAST(try_strptime(cost."Fiscal Year End Date", '%m/%d/%Y') AS DATE) AS fiscal_year_end,
  own.owner_count,
  own.has_pe AS has_private_equity_owner,
  own.top_owner,
  CASE substr(coalesce(lpad(enr."CCN", 6, '0'), cost.ccn), 3, 1)
    WHEN 'S' THEN 'psychiatric_unit' WHEN 'M' THEN 'psychiatric_unit'
    WHEN 'T' THEN 'rehabilitation_unit' WHEN 'R' THEN 'rehabilitation_unit'
    WHEN 'U' THEN 'swing_bed' WHEN 'W' THEN 'swing_bed' WHEN 'Y' THEN 'swing_bed' WHEN 'Z' THEN 'swing_bed'
  END AS unit_type
FROM enr
FULL OUTER JOIN cost ON cost.ccn = lpad(enr."CCN", 6, '0')
LEFT JOIN own ON own.ccn = lpad(enr."CCN", 6, '0')
WHERE coalesce(enr."CCN", cost.ccn) IS NOT NULL
-- A CCN can carry more than one PECOS enrollment; keep the one with a cost report.
QUALIFY row_number() OVER (PARTITION BY coalesce(lpad(enr."CCN", 6, '0'), cost.ccn) ORDER BY cost."Number of Beds" IS NULL, enr."ENROLLMENT ID") = 1
