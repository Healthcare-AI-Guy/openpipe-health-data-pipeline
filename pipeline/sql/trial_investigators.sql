-- ClinicalTrials.gov: the people named on each US interventional study, as published: study-level officials
-- (principal investigator, study chair, study director) and, for sites that are recruiting, site investigators.
-- Names are parsed by pipeline/names.ts when the download is flattened (pipeline/fetch/ctgov.ts).
--
-- ClinicalTrials.gov has no NPI. npi is our link to `providers`, made only when ALL of this holds:
--   - the name parses as one person's first and last name, and the investigator can be placed in a state;
--   - exactly one individual in the NPI registry has that first name and family name in that state.
--   - that registry entry is a doctoral-level clinician (credential MD, DO, PhD, PharmD, DDS ... or a physician,
--     psychologist, dentist, pharmacist, optometrist or podiatrist taxonomy), and is a physician when the trial
--     lists the person as MD or DO.
-- match_confidence then grades the link:
--   high    the registry address is in the same city or ZIP as the investigator's site
--   medium  same state only, and fewer than five people in the whole registry share the name
--           (matching names against the wrong state on purpose showed that about half of the others were chance)
-- A unique name whose registry entry fails the third test (a technician, a nurse with the same name) is NOT linked.
-- No link is made on a national name match, on initials, or when two registry entries share the name.
WITH inv AS (
  SELECT * FROM read_json('{{raw}}/ctgov/investigators.ndjson', format = 'newline_delimited', columns = {
    nct_id: 'VARCHAR', source: 'VARCHAR', role: 'VARCHAR', name: 'VARCHAR', affiliation: 'VARCHAR', facility: 'VARCHAR', city: 'VARCHAR',
    state: 'VARCHAR', zip5: 'VARCHAR', state_basis: 'VARCHAR', first_name: 'VARCHAR', last_name: 'VARCHAR', first_key: 'VARCHAR',
    last_key: 'VARCHAR', physician: 'BOOLEAN'
  })
),
prov AS (
  SELECT npi, state, upper(trim(city)) AS city, zip5,
    regexp_replace(upper(strip_accents(split_part(trim(replace(first_name, '.', ' ')), ' ', 1))), '[^A-Z]', '', 'g') AS first_key,
    regexp_replace(upper(strip_accents(last_name)), '[^A-Z]', '', 'g') AS last_key,
    regexp_replace(upper(coalesce(credentials, '')), '[^A-Z ,/]', '', 'g') AS cred,
    taxonomy_code
  FROM read_parquet('{{parquet}}/providers.parquet')
  WHERE entity_type = 'I' AND first_name IS NOT NULL AND last_name IS NOT NULL AND state IS NOT NULL
),
uniq AS (
  SELECT state, first_key, last_key, any_value(npi) AS npi, any_value(city) AS city, any_value(zip5) AS zip5, any_value(cred) AS cred, any_value(taxonomy_code) AS taxonomy_code
  FROM prov
  WHERE length(first_key) >= 2 AND length(last_key) >= 2
  GROUP BY 1, 2, 3
  HAVING count(*) = 1
),
national AS (
  SELECT first_key, last_key, count(*) AS namesakes FROM prov GROUP BY 1, 2
),
linked AS (
  SELECT inv.*, CASE WHEN n.namesakes < 5 OR upper(inv.city) = u.city OR inv.zip5 = u.zip5 THEN u.npi END AS npi,
    (upper(inv.city) = u.city OR inv.zip5 = u.zip5) IS TRUE AS same_place,
    (regexp_matches(u.cred, '(^|[ ,/])(MD|DO|MBBS|PHD|PSYD|DDS|DMD|PHARMD|DPM|OD|DNP|SCD|DRPH|EDD)([ ,/]|$)')
      OR regexp_matches(coalesce(u.taxonomy_code, ''), '^(20|12|103T|1835|152W|213E)')) AS doctoral,
    (regexp_matches(u.cred, '(^|[ ,/])(MD|DO|MBBS)([ ,/]|$)') OR coalesce(u.taxonomy_code, '') LIKE '20%') AS registry_physician
  FROM inv
  LEFT JOIN uniq u ON u.state = inv.state AND u.first_key = inv.first_key AND u.last_key = inv.last_key
  LEFT JOIN national n ON n.first_key = inv.first_key AND n.last_key = inv.last_key
)
SELECT
  row_number() OVER (ORDER BY nct_id, source, name, facility, role) AS id,
  nct_id, source, role, name, affiliation, facility, city, state, zip5, state_basis,
  CASE WHEN doctoral AND NOT (physician AND NOT registry_physician) THEN npi END AS npi,
  CASE
    WHEN npi IS NULL OR NOT doctoral OR (physician AND NOT registry_physician) THEN NULL
    WHEN same_place THEN 'high'
    ELSE 'medium'
  END AS match_confidence
FROM linked
