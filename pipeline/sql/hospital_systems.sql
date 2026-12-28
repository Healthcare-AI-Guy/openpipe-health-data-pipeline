-- Health system per hospital, from the Medicare cost report (form CMS-2552-10, worksheet S-2 part I):
-- line 140 asks whether the hospital is part of a chain organization and for the chain's home office
-- number; lines 141 to 143 give the home office's name and address. Hospitals type these in by hand,
-- so one system appears under many spellings and a few mistyped numbers. Resolution, in order:
--   name_key  = the reported name, upper-cased, punctuation and legal suffixes removed
--   system_id = the home office number most often reported with that name_key, then (one more hop)
--               the number most often reported by the name that number is usually filed under.
--               That folds "HCA", "HCA INC." and "HCA HEALTHCARE" together and repairs typos.
--               A name never filed with a number gets 'N:' || name_key.
--   system_name = the most common spelling among all hospitals resolved to the system_id.
-- Regions of one system often report their own home office (Ascension Texas, Via Christi), and the reports are
-- older than recent sales. So for the large systems in `parents`, CMS's current ownership filings decide:
--   a hospital goes to a parent that controls it: over half owned, a direct owner with no percentage, or
--   operational control. Minority partners do not count (Ascension holds 20% of Henry Ford Health).
--   a hospital with no owner organization on file follows its reported system when most of that system moved.
-- `parents` is reviewed by hand, because many owners on file are holding companies, lenders or managers.
-- One row per hospital CCN that reports being part of a chain (its latest cost report wins) or that one of these
-- parents owns by more than half.
WITH parents(owner_key, parent_id, parent_name) AS (
  VALUES
    ('ADVOCATE HEALTH INC', '14H036', 'ADVOCATE HEALTH'),
    ('ASCENSION HEALTH SYSTEM', '269008', 'ASCENSION'),
    ('ASCENSION VIA CHRISTI HEALTH INC', '269008', 'ASCENSION'),
    ('CENTRAL INDIANA HEALTH SYSTEMS INC', '269008', 'ASCENSION'),
    ('SACRED HEART HOSPITAL OF PENSACOLA', '269008', 'ASCENSION'),
    ('ST JOHN HEALTH SYSTEM', '269008', 'ASCENSION'),
    ('ST VINCENT S HEALTH SYSTEM INC', '269008', 'ASCENSION'),
    ('AVERA HEALTH', 'H15762', 'AVERA HEALTH'),
    ('AVERA MCKENNAN', 'H15762', 'AVERA HEALTH'),
    ('BON SECOURS MERCY HEALTH INC', 'HB0923', 'BON SECOURS MERCY HEALTH'),
    ('CHRISTUS HEALTH', 'HO9452', 'CHRISTUS HEALTH'),
    ('COMMONSPIRIT HEALTH', 'HB1601', 'COMMONSPIRIT HEALTH'),
    ('CATHOLIC HEALTHCARE WEST II', 'HB1601', 'COMMONSPIRIT HEALTH'),
    ('DIGNITY COMMUNITY CARE', 'HB1601', 'COMMONSPIRIT HEALTH'),
    ('HCA HEALTHCARE INC', '44H070', 'HCA'),
    ('KAISER FOUNDATION HOSPICE 12', 'HB0532', 'KAISER FOUNDATION HOSPITALS'),
    ('MAYO CLINIC ROCHESTER', 'HB0480', 'MAYO CLINIC'),
    ('SISTERS OF MERCY HEALTH SYSTEM', '37H009', 'MERCY'),
    ('MERCY HEALTH OKLAHOMA COMMUNITIES', '37H009', 'MERCY'),
    ('MERCY HEALTH NORTHWEST ARKANSAS COMMUNITIES', '37H009', 'MERCY'),
    ('NORTHWELL INC', 'HB2348', 'NORTHWELL HEALTH'),
    ('OCHSNER CLINIC FOUNDATION', 'HB0046', 'OCHSNER HEALTH'),
    ('PRIME HEALTHCARE SERVICES INC', 'HB0024', 'PRIME HEALTHCARE'),
    ('PRIME HEALTHCARE FOUNDATION INC', 'HB0024', 'PRIME HEALTHCARE'),
    ('PROVIDENCE ST JOSEPH HEALTH', 'HB0456', 'PROVIDENCE'),
    ('PROVIDENCE HEALTH SYSTEM WASHINGTON', 'HB0456', 'PROVIDENCE'),
    ('SANFORD', 'HB0667', 'SANFORD HEALTH'),
    ('TRINITY HEALTH MICHIGAN', 'HB1432', 'TRINITY HEALTH'),
    ('UPMC', 'HO0067', 'UPMC'),
    ('WEST VIRGINIA UNITED HEALTH SYSTEM INC', 'HB1531', 'WEST VIRGINIA UNIVERSITY HEALTH SYSTEM')
),
owners AS (
  SELECT ccn, trim(regexp_replace(upper(owner_name), '[^0-9A-Z&]+', ' ', 'g')) AS owner_key,
    contains(role, 'OWNERSHIP INTEREST') OR role = 'OTHER' AS is_share, contains(role, ' DIRECT OWNERSHIP') AS is_direct,
    role = 'OPERATIONAL/MANAGERIAL CONTROL' AS is_control, pct_ownership
  FROM read_parquet('{{parquet}}/hospital_owners.parquet')
  WHERE owner_type = 'O' AND regexp_matches(ccn, '^[0-9]+$')
),
controlled AS (  -- no hospital has two of these parents; the larger share would win
  SELECT ccn, parent_id, coalesce(is_share AND pct_ownership > 50, false) AS is_majority
  FROM owners JOIN parents USING (owner_key)
  WHERE ((is_share AND pct_ownership > 50) OR (is_direct AND pct_ownership IS NULL) OR is_control)
    AND ccn <> '504014' -- Inland Northwest Behavioral Health: run by Universal Health Services, Providence is the partner
  QUALIFY row_number() OVER (PARTITION BY ccn ORDER BY is_majority DESC, pct_ownership DESC NULLS LAST, parent_id) = 1
),
alpha AS (
  SELECT * FROM read_csv('{{raw}}/hcris/hosp10_2024_alpha.csv', header = false, all_varchar = true,
    names = ['rpt', 'wksht', 'line', 'col', 'val'])
  WHERE wksht = 'S200001' AND line IN ('00300', '02000', '14000', '14100', '14300')
),
rpt AS (
  SELECT rpt,
    upper(lpad(trim(max(val) FILTER (WHERE line = '00300' AND col = '00200')), 6, '0')) AS ccn,
    CAST(try_strptime(max(val) FILTER (WHERE line = '02000' AND col = '00200'), '%m/%d/%Y') AS DATE) AS fiscal_year_end,
    upper(trim(max(val) FILTER (WHERE line = '14000' AND col = '00100'))) AS in_chain,
    nullif(regexp_replace(upper(max(val) FILTER (WHERE line = '14000' AND col = '00200')), '[^0-9A-Z]', '', 'g'), '') AS ho_number,
    -- Some filers type the field label into the field: "NAME:  BANNER HEALTH".
    nullif(trim(regexp_replace(regexp_replace(upper(max(val) FILTER (WHERE line = '14100' AND col = '00100')), '^\s*NAME\s*:', ''), '\s+', ' ', 'g')), '') AS ho_name,
    nullif(trim(upper(max(val) FILTER (WHERE line = '14300' AND col = '00100'))), '') AS ho_city,
    nullif(trim(upper(max(val) FILTER (WHERE line = '14300' AND col = '00200'))), '') AS ho_state
  FROM alpha GROUP BY rpt
),
latest AS (
  -- A hospital that changed hands files two reports in a year; the later one says who runs it now.
  SELECT * FROM rpt WHERE ccn IS NOT NULL
  QUALIFY row_number() OVER (PARTITION BY ccn ORDER BY fiscal_year_end DESC NULLS LAST, rpt DESC) = 1
),
one AS (
  SELECT *,
    nullif(trim(regexp_replace(regexp_replace(regexp_replace(ho_name, '[^0-9A-Z& ]', ' ', 'g'),
      '\b(INCORPORATED|INC|CORPORATION|CORP|COMPANY|CO|LLC|LLP|LP|LTD|THE|HOME OFFICE)\b', ' ', 'g'), '\s+', ' ', 'g')), '') AS name_key
  FROM latest
  WHERE in_chain = 'Y' AND ho_name IS NOT NULL AND ho_name NOT IN ('N/A', 'NA', 'NONE', 'SAME', 'UNKNOWN')
),
num_of_key AS (  -- the number each name is most often filed with
  SELECT name_key, ho_number FROM (SELECT name_key, ho_number, count(*) AS n FROM one WHERE ho_number IS NOT NULL AND name_key IS NOT NULL GROUP BY 1, 2)
  QUALIFY row_number() OVER (PARTITION BY name_key ORDER BY n DESC, ho_number) = 1
),
key_of_num AS (  -- the name each number is most often filed under
  SELECT ho_number, name_key FROM (SELECT ho_number, name_key, count(*) AS n FROM one WHERE ho_number IS NOT NULL AND name_key IS NOT NULL GROUP BY 1, 2)
  QUALIFY row_number() OVER (PARTITION BY ho_number ORDER BY n DESC, name_key) = 1
),
resolved AS (
  SELECT one.*,
    coalesce(hop2.ho_number, hop1.ho_number, one.ho_number, 'N:' || one.name_key) AS system_id
  FROM one
  LEFT JOIN num_of_key hop1 ON hop1.name_key = one.name_key
  LEFT JOIN key_of_num k ON k.ho_number = coalesce(hop1.ho_number, one.ho_number)
  LEFT JOIN num_of_key hop2 ON hop2.name_key = k.name_key
  WHERE one.name_key IS NOT NULL
),
moved_systems AS (  -- reported systems most of whose hospitals one parent controls
  SELECT system_id, parent_id
  FROM (SELECT r.system_id, c.parent_id, count(*) AS n, sum(count(*)) OVER (PARTITION BY r.system_id) AS total
    FROM resolved r LEFT JOIN controlled c USING (ccn) GROUP BY 1, 2)
  WHERE parent_id IS NOT NULL AND n > total / 2
),
placed AS (
  SELECT r.* REPLACE (coalesce(c.parent_id, m.parent_id, r.system_id) AS system_id)
  FROM resolved r
  LEFT JOIN controlled c USING (ccn)
  LEFT JOIN moved_systems m ON m.system_id = r.system_id AND r.ccn NOT IN (SELECT ccn FROM owners)
  UNION ALL BY NAME
  SELECT ccn, parent_id AS system_id FROM controlled WHERE is_majority AND ccn NOT IN (SELECT ccn FROM resolved)
),
named AS (
  SELECT system_id, ho_name AS system_name FROM (SELECT system_id, ho_name, count(*) AS n FROM placed GROUP BY 1, 2)
  QUALIFY row_number() OVER (PARTITION BY system_id ORDER BY n DESC, length(ho_name) DESC, ho_name) = 1
)
SELECT
  r.ccn,
  r.system_id,
  coalesce(p.parent_name, named.system_name) AS system_name,
  CAST(count(*) OVER (PARTITION BY r.system_id) AS INTEGER) AS system_hospitals,
  r.ho_name AS reported_name,
  r.ho_number AS reported_number,
  -- Most hospitals of these two report a regional office, so the parent's own city, as filed by it, is given instead.
  CASE r.system_id WHEN '269008' THEN 'ST. LOUIS' WHEN '37H009' THEN 'CHESTERFIELD' ELSE r.ho_city END AS home_office_city,
  CASE WHEN r.system_id IN ('269008', '37H009') THEN 'MO' WHEN regexp_matches(r.ho_state, '^[A-Z]{2}$') THEN r.ho_state END AS home_office_state,
  r.fiscal_year_end
FROM placed r JOIN named USING (system_id)
LEFT JOIN (SELECT DISTINCT parent_id, parent_name FROM parents) p ON p.parent_id = r.system_id
