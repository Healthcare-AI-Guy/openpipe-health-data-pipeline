-- Hospital Price Transparency Enforcement Activities and Outcomes: every action CMS has taken on a hospital under
-- the price transparency rule (45 CFR 180) since 2021, one row per action: Warning Notice, CAP Request (corrective
-- action plan), CMP Notice (civil monetary penalty), Closure Notice, Met Requirements, Administrative Closure.
-- A case (case_id) is one review of one hospital and can have several actions over time.
--
-- CMS publishes the hospital's name, street address, city and state, and NO identifier. ccn is our link to
-- `hospitals`, and match_method says how it was made:
--   name_city             high    exactly one hospital in that state and city has the same normalized name
--   name_city_address     high    several do (an old and a new provider number); exactly one is at the same street address
--   address_similar_name  medium  no name match; exactly one hospital at that street address in that city, and at least
--                                 half of the distinctive words of the two names are shared (a rebrand, a system prefix)
--   name_state            medium  no match in the city; exactly one hospital in the state has the same name of three or
--                                 more words (the city is written differently: a suburb, a typo)
-- Anything else stays NULL: a different hospital at the same address (a specialty hospital inside a host hospital),
-- two candidates that cannot be told apart, or a hospital we do not hold. A wrong CCN is worse than none.
--
-- Names are compared upper-case, without accents or punctuation, with legal suffixes (INC, LLC) dropped and common
-- abbreviations spelled out (ST = SAINT, MT = MOUNT, CTR = CENTER, MED = MEDICAL, HOSP = HOSPITAL, HEALTHCARE = HEALTH).
-- Candidates are the name and legal name in `hospitals` plus the Care Compare facility name, for six-digit CCNs only:
-- a CCN with a letter in it is a unit of a hospital (swing beds, psychiatric or rehabilitation unit), not the hospital.
WITH act AS (
  SELECT
    row_number() OVER (ORDER BY TRY_CAST("Case_ID" AS INTEGER), try_strptime("Date_of_Action", '%m/%d/%Y'), "Action") AS id,
    TRY_CAST("Case_ID" AS INTEGER) AS case_id,
    trim(regexp_replace("Hosp_Name", '[\s\x{00A0}]+', ' ', 'g')) AS hospital_name,
    nullif(trim(regexp_replace("Hosp_Address", '[\s\x{00A0}]+', ' ', 'g')), '') AS address,
    nullif(trim(regexp_replace("City", '[\s\x{00A0}]+', ' ', 'g')), '') AS city,
    upper(trim("State")) AS state,
    trim("Action") AS action,
    CAST(try_strptime("Date_of_Action", '%m/%d/%Y') AS DATE) AS action_date
  FROM read_csv('{{raw}}/signals/price_transparency.utf8.csv', header = true, all_varchar = true)
  WHERE nullif(trim("Hosp_Name"), '') IS NOT NULL
),
-- One row per distinct hospital as written in the actions file, and one per candidate name of each hospital we hold.
named AS (
  SELECT DISTINCT 'action' AS side, hospital_name || '|' || coalesce(address, '') || '|' || coalesce(city, '') || '|' || state AS ref,
    hospital_name AS name, city, state, address
  FROM act
  UNION ALL
  SELECT 'hospital', ccn, name, city, state, address FROM read_parquet('{{parquet}}/hospitals.parquet')
  WHERE regexp_matches(ccn, '^[0-9]{6}$') AND name IS NOT NULL
  UNION ALL
  SELECT 'hospital', ccn, dba, city, state, address FROM read_parquet('{{parquet}}/hospitals.parquet')
  WHERE regexp_matches(ccn, '^[0-9]{6}$') AND dba IS NOT NULL
  UNION ALL
  SELECT 'hospital', g."Facility ID", g."Facility Name", g."City/Town", g."State", g."Address"
  FROM read_csv('{{raw}}/care_general.csv', header = true, all_varchar = true) g
  WHERE regexp_matches(g."Facility ID", '^[0-9]{6}$') AND g."Facility ID" IN (SELECT ccn FROM read_parquet('{{parquet}}/hospitals.parquet'))
),
keyed AS (
  SELECT side, ref, upper(trim(state)) AS state,
    -- name key
    trim(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(
      ' ' || regexp_replace(regexp_replace(upper(strip_accents(regexp_replace(replace(name, '&', ' AND '), '[''’‘`]', '', 'g'))), '[^A-Z0-9 ]', ' ', 'g'), ' +', ' ', 'g') || ' ',
      ' (THE|INC|LLC|LLP|LP|LTD|CORP|CORPORATION|CO|COMPANY|PC|PA|PLLC) ', ' ', 'g'),
      ' (THE|INC|LLC|LLP|LP|LTD|CORP|CORPORATION|CO|COMPANY|PC|PA|PLLC) ', ' ', 'g'),
      ' (ST|STE) ', ' SAINT ', 'g'), ' MT ', ' MOUNT ', 'g'), ' FT ', ' FORT ', 'g'),
      ' (CTR|CNTR|CENTRE) ', ' CENTER ', 'g'), ' (MED|MEDCL) ', ' MEDICAL ', 'g'), ' (HOSP|HSPTL) ', ' HOSPITAL ', 'g'),
      ' (REGL|REG) ', ' REGIONAL ', 'g'), ' (HLTH|HEALTHCARE) ', ' HEALTH ', 'g'), ' UNIV ', ' UNIVERSITY ', 'g')) AS name_key,
    -- city key
    trim(regexp_replace(regexp_replace(regexp_replace(
      ' ' || regexp_replace(regexp_replace(upper(strip_accents(regexp_replace(coalesce(city, ''), '[''’‘`]', '', 'g'))), '[^A-Z0-9 ]', ' ', 'g'), ' +', ' ', 'g') || ' ',
      ' (ST|STE) ', ' SAINT ', 'g'), ' MT ', ' MOUNT ', 'g'), ' FT ', ' FORT ', 'g')) AS city_key,
    -- street key: the house number and the first word of the street, without a leading compass point or an ordinal ending
    nullif(trim(
      regexp_extract(upper(trim(coalesce(address, ''))), '^([0-9]+)', 1) || ' ' ||
      regexp_replace(regexp_extract(regexp_replace(regexp_replace(upper(trim(coalesce(address, ''))), '^[0-9]+[ -]*', ''), '^(N|S|E|W|NE|NW|SE|SW|NORTH|SOUTH|EAST|WEST)[. ]+', ''), '^([0-9A-Z]+)', 1), '(ST|ND|RD|TH)$', '')
    ), '') AS street_key
  FROM named
),
k AS (
  SELECT *,
    -- distinctive words: what is left of a name once the words every hospital has are removed
    list_filter(string_split(name_key, ' '), lambda t: t NOT IN ('HOSPITAL', 'MEDICAL', 'CENTER', 'HEALTH', 'REGIONAL', 'OF', 'AND', 'AT', 'SYSTEM', 'CAMPUS', 'MEMORIAL', 'COMMUNITY', 'GENERAL', 'CLINIC', 'COUNTY', '')) AS words,
    -- a street key needs a house number and a street word to count
    regexp_matches(coalesce(street_key, ''), '^[0-9]+ [0-9A-Z]+') AS has_street
  FROM keyed
),
a AS (SELECT * FROM k WHERE side = 'action'),
h AS (SELECT DISTINCT ref AS ccn, state, name_key, city_key, street_key, has_street, words FROM k WHERE side = 'hospital'),
by_name AS (
  SELECT a.ref, list(DISTINCT h.ccn ORDER BY h.ccn) AS ccns
  FROM a JOIN h ON h.state = a.state AND h.city_key = a.city_key AND h.name_key = a.name_key
  GROUP BY 1
),
by_street AS (
  SELECT a.ref, list(DISTINCT h.ccn ORDER BY h.ccn) AS ccns
  FROM a JOIN h ON h.state = a.state AND h.city_key = a.city_key AND h.street_key = a.street_key AND a.has_street AND h.has_street
  GROUP BY 1
),
by_street_similar AS (
  SELECT a.ref, list(DISTINCT h.ccn ORDER BY h.ccn) AS ccns
  FROM a JOIN h ON h.state = a.state AND h.city_key = a.city_key AND h.street_key = a.street_key AND a.has_street AND h.has_street
  WHERE len(list_distinct(list_concat(a.words, h.words))) > 0
    AND len(list_intersect(a.words, h.words)) * 2 >= len(list_distinct(list_concat(a.words, h.words)))
  GROUP BY 1
),
by_state_name AS (
  SELECT a.ref, list(DISTINCT h.ccn ORDER BY h.ccn) AS ccns
  FROM a JOIN h ON h.state = a.state AND h.name_key = a.name_key
  WHERE len(string_split(a.name_key, ' ')) >= 3
  GROUP BY 1
),
matched AS (
  SELECT a.ref,
    CASE
      WHEN len(n.ccns) = 1 THEN 'name_city'
      WHEN len(n.ccns) > 1 AND len(list_intersect(n.ccns, coalesce(s.ccns, []))) = 1 THEN 'name_city_address'
      WHEN n.ccns IS NULL AND len(ss.ccns) = 1 THEN 'address_similar_name'
      WHEN n.ccns IS NULL AND ss.ccns IS NULL AND len(sn.ccns) = 1 THEN 'name_state'
    END AS match_method,
    CASE
      WHEN len(n.ccns) = 1 THEN n.ccns[1]
      WHEN len(n.ccns) > 1 AND len(list_intersect(n.ccns, coalesce(s.ccns, []))) = 1 THEN list_intersect(n.ccns, s.ccns)[1]
      WHEN n.ccns IS NULL AND len(ss.ccns) = 1 THEN ss.ccns[1]
      WHEN n.ccns IS NULL AND ss.ccns IS NULL AND len(sn.ccns) = 1 THEN sn.ccns[1]
    END AS ccn
  FROM a
  LEFT JOIN by_name n ON n.ref = a.ref
  LEFT JOIN by_street s ON s.ref = a.ref
  LEFT JOIN by_street_similar ss ON ss.ref = a.ref
  LEFT JOIN by_state_name sn ON sn.ref = a.ref
)
SELECT
  act.id,
  act.case_id,
  act.hospital_name,
  act.address,
  act.city,
  act.state,
  act.action,
  act.action_date,
  m.ccn,
  CASE WHEN m.match_method IN ('name_city', 'name_city_address') THEN 'high' WHEN m.match_method IS NOT NULL THEN 'medium' END AS match_confidence,
  m.match_method,
  CAST('{{released}}' AS DATE) AS as_of
FROM act
LEFT JOIN matched m ON m.ref = act.hospital_name || '|' || coalesce(act.address, '') || '|' || coalesce(act.city, '') || '|' || act.state
