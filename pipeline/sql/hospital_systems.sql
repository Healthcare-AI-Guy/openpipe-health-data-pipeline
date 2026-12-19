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
-- One row per hospital CCN that reports being part of a chain; its latest cost report wins.
WITH alpha AS (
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
named AS (
  SELECT system_id, ho_name AS system_name FROM (SELECT system_id, ho_name, count(*) AS n FROM resolved GROUP BY 1, 2)
  QUALIFY row_number() OVER (PARTITION BY system_id ORDER BY n DESC, length(ho_name) DESC, ho_name) = 1
)
SELECT
  r.ccn,
  r.system_id,
  named.system_name,
  CAST(count(*) OVER (PARTITION BY r.system_id) AS INTEGER) AS system_hospitals,
  r.ho_name AS reported_name,
  r.ho_number AS reported_number,
  r.ho_city AS home_office_city,
  CASE WHEN regexp_matches(r.ho_state, '^[A-Z]{2}$') THEN r.ho_state END AS home_office_state,
  r.fiscal_year_end
FROM resolved r JOIN named USING (system_id)
