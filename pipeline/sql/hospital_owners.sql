-- Hospital All Owners: every owner and managing-control party per hospital CCN.
WITH enr AS (
  SELECT "ENROLLMENT ID" AS enrollment_id, lpad("CCN", 6, '0') AS ccn
  FROM read_csv('{{raw}}/hospital_enrollments.csv', header = true, all_varchar = true)
  WHERE "CCN" IS NOT NULL AND trim("CCN") <> ''
  QUALIFY row_number() OVER (PARTITION BY "ENROLLMENT ID" ORDER BY "CCN") = 1
)
SELECT
  row_number() OVER (ORDER BY enr.ccn, o."ASSOCIATE ID - OWNER", o."ROLE CODE - OWNER", o."ENROLLMENT ID", o) AS id,
  enr.ccn,
  coalesce(nullif(o."ORGANIZATION NAME - OWNER", ''),
           nullif(trim(concat_ws(' ', o."FIRST NAME - OWNER", o."LAST NAME - OWNER")), ''), 'UNKNOWN') AS owner_name,
  nullif(o."TYPE - OWNER", '') AS owner_type,
  nullif(o."ROLE TEXT - OWNER", '') AS role,
  nullif(o."TITLE - OWNER", '') AS title,
  CAST(coalesce(try_strptime(o."ASSOCIATION DATE - OWNER", '%Y-%m-%d'),
                try_strptime(o."ASSOCIATION DATE - OWNER", '%m/%d/%Y')) AS DATE) AS association_date,
  TRY_CAST(o."PERCENTAGE OWNERSHIP" AS DOUBLE) AS pct_ownership,
  o."PRIVATE EQUITY COMPANY - OWNER" = 'Y' AS is_private_equity,
  o."REIT - OWNER" = 'Y' AS is_reit,
  o."HOLDING COMPANY - OWNER" = 'Y' AS is_holding_company,
  o."FOR PROFIT - OWNER" = 'Y' AS is_for_profit
FROM read_csv('{{raw}}/hospital_owners.csv', header = true, all_varchar = true) o
JOIN enr ON enr.enrollment_id = o."ENROLLMENT ID"
