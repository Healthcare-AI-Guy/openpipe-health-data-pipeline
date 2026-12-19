-- Changes of ownership (CHOW) of hospitals and skilled nursing facilities, as recorded in Medicare enrollment (PECOS):
-- the buyer's enrollment, the seller's enrollment, the kind of change and the date it took effect.
-- One row per buyer enrollment, seller enrollment and effective date, exactly as CMS lists them.
--
-- chow_type: CH is a change of ownership (the provider number, the CCN, passes to the buyer, so buyer and seller CCN
-- are the same). AM is an acquisition/merger (the seller's provider number is retired into the buyer's, so they differ).
--
-- buyer_top_owner and seller_top_owner come from the companion Owner Information files: the organization, other than
-- the enrolled entity itself, that discloses the largest ownership percentage of that enrollment. NULL when no
-- organization discloses a share.
--
-- facility_name, city and state are ours: looked up by the buyer's CCN in hospitals (hospital rows) or facilities
-- (nursing home rows). When the CCN is not there, the name falls back to the buyer's doing-business-as name and the
-- state to the buyer's enrollment state.
WITH chow AS (
  SELECT 'hospital' AS facility_kind, * FROM read_csv('{{raw}}/signals/hospital_chow.utf8.csv', header = true, all_varchar = true)
  UNION ALL BY NAME
  SELECT 'nursing_home' AS facility_kind, * FROM read_csv('{{raw}}/signals/snf_chow.utf8.csv', header = true, all_varchar = true)
),
own AS (
  SELECT 'hospital' AS facility_kind, * FROM read_csv('{{raw}}/signals/hospital_chow_owners.utf8.csv', header = true, all_varchar = true)
  UNION ALL BY NAME
  SELECT 'nursing_home' AS facility_kind, * FROM read_csv('{{raw}}/signals/snf_chow_owners.utf8.csv', header = true, all_varchar = true)
),
top_owner AS (
  SELECT facility_kind, "ENROLLMENT ID" AS enrollment_id,
    first(trim(regexp_replace("ORGANIZATION NAME - OWNER", '[\s\x{00A0}]+', ' ', 'g'))
          ORDER BY TRY_CAST("PERCENTAGE OWNERSHIP" AS DOUBLE) DESC, "ORGANIZATION NAME - OWNER") AS top_owner
  FROM own
  WHERE "TYPE - OWNER" = 'O'
    AND nullif(trim("ORGANIZATION NAME - OWNER"), '') IS NOT NULL
    AND TRY_CAST("PERCENTAGE OWNERSHIP" AS DOUBLE) > 0
    AND "ASSOCIATE ID - OWNER" IS DISTINCT FROM "ASSOCIATE ID"
  GROUP BY 1, 2
),
c AS (
  SELECT
    facility_kind,
    -- A CCN that lost its leading zero is padded back; a longer or lettered one (13Z309, a swing-bed unit) is kept as written.
    CASE WHEN regexp_matches(trim("CCN - BUYER"), '^[0-9]{1,5}$') THEN lpad(trim("CCN - BUYER"), 6, '0') ELSE nullif(upper(trim("CCN - BUYER")), '') END AS buyer_ccn,
    CASE WHEN regexp_matches(trim("CCN - SELLER"), '^[0-9]{1,5}$') THEN lpad(trim("CCN - SELLER"), 6, '0') ELSE nullif(upper(trim("CCN - SELLER")), '') END AS seller_ccn,
    CASE "CHOW TYPE CODE" WHEN 'CH' THEN 'change_of_ownership' WHEN 'AM' THEN 'acquisition_merger' ELSE lower(replace(replace(trim("CHOW TYPE TEXT"), '/', '_'), ' ', '_')) END AS chow_type,
    CAST(try_strptime("EFFECTIVE DATE", '%m/%d/%Y') AS DATE) AS effective_date,
    "ENROLLMENT ID - BUYER" AS buyer_enrollment_id,
    nullif(trim(regexp_replace("ORGANIZATION NAME - BUYER", '[\s\x{00A0}]+', ' ', 'g')), '') AS buyer_name,
    nullif(trim(regexp_replace("DOING BUSINESS AS NAME - BUYER", '[\s\x{00A0}]+', ' ', 'g')), '') AS buyer_dba,
    TRY_CAST("NPI - BUYER" AS BIGINT) AS buyer_npi,
    nullif(trim("ENROLLMENT STATE - BUYER"), '') AS buyer_state,
    "ENROLLMENT ID - SELLER" AS seller_enrollment_id,
    nullif(trim(regexp_replace("ORGANIZATION NAME - SELLER", '[\s\x{00A0}]+', ' ', 'g')), '') AS seller_name,
    nullif(trim(regexp_replace("DOING BUSINESS AS NAME - SELLER", '[\s\x{00A0}]+', ' ', 'g')), '') AS seller_dba,
    TRY_CAST("NPI - SELLER" AS BIGINT) AS seller_npi
  FROM chow
  WHERE "ENROLLMENT ID - BUYER" IS NOT NULL
),
nh AS (
  SELECT facility_id, name, city, state FROM read_parquet('{{parquet}}/facilities.parquet') WHERE facility_type = 'nursing_home'
)
SELECT
  row_number() OVER (ORDER BY c.facility_kind, c.effective_date, c.buyer_enrollment_id, c.seller_enrollment_id) AS id,
  c.facility_kind,
  CASE WHEN c.facility_kind = 'hospital' THEN c.buyer_ccn END AS ccn,
  CASE WHEN c.facility_kind = 'nursing_home' THEN c.buyer_ccn END AS facility_id,
  coalesce(h.name, nh.name, c.buyer_dba, c.buyer_name) AS facility_name,
  coalesce(h.city, nh.city) AS city,
  coalesce(h.state, nh.state, c.buyer_state) AS state,
  c.chow_type,
  c.effective_date,
  c.buyer_name,
  c.buyer_dba,
  c.buyer_npi,
  c.buyer_enrollment_id,
  bo.top_owner AS buyer_top_owner,
  c.seller_name,
  c.seller_dba,
  c.seller_npi,
  c.seller_enrollment_id,
  c.seller_ccn,
  so.top_owner AS seller_top_owner,
  CAST('{{released}}' AS DATE) AS as_of
FROM c
LEFT JOIN read_parquet('{{parquet}}/hospitals.parquet') h ON c.facility_kind = 'hospital' AND h.ccn = c.buyer_ccn
LEFT JOIN nh ON c.facility_kind = 'nursing_home' AND nh.facility_id = c.buyer_ccn
LEFT JOIN top_owner bo ON bo.facility_kind = c.facility_kind AND bo.enrollment_id = c.buyer_enrollment_id
LEFT JOIN top_owner so ON so.facility_kind = c.facility_kind AND so.enrollment_id = c.seller_enrollment_id
