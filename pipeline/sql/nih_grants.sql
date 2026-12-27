-- NIH RePORTER: funded projects at US organizations, one row per project-year and principal investigator.
-- A project with three PIs has three rows that all repeat the project's award_amount: filter is_contact_pi to
-- count each project once. Subprojects (cores and projects inside a center grant) are rows of their own, and their
-- cost is already inside the parent award: filter NOT is_subproject when adding up money.
--
-- RePORTER has no NPI. npi is our link to `providers`, with the same rule as trial_investigators: exactly one
-- individual in the NPI registry with that first and family name in the organization's state, and that entry is a
-- doctoral-level clinician (by credential or taxonomy). match_confidence:
--   high    the registry address is in the organization's city
--   medium  same state only, and nobody else in the registry has that name in any state
--           (matching names against the wrong state on purpose showed that about 80% of the others were chance)
-- RePORTER gives each investigator one profile_id, so a profile that reaches several NPIs keeps the one 'high' NPI, or none.
-- A unique name whose registry entry is not a doctoral-level clinician is NOT linked.
-- Most NIH investigators are scientists without an NPI, so most rows have none.
WITH proj AS (
  SELECT * FROM read_json('{{raw}}/nih_projects.ndjson', format = 'newline_delimited', columns = {
    appl_id: 'BIGINT', subproject_id: 'VARCHAR', fiscal_year: 'INTEGER', project_num: 'VARCHAR', core_project_num: 'VARCHAR',
    activity_code: 'VARCHAR',
    organization: 'STRUCT(org_name VARCHAR, org_city VARCHAR, org_state VARCHAR, org_zipcode VARCHAR, org_country VARCHAR)',
    organization_type: 'STRUCT(name VARCHAR)',
    principal_investigators: 'STRUCT(profile_id BIGINT, first_name VARCHAR, middle_name VARCHAR, last_name VARCHAR, is_contact_pi BOOLEAN, title VARCHAR)[]',
    agency_ic_admin: 'STRUCT(abbreviation VARCHAR, name VARCHAR)',
    award_amount: 'DOUBLE', direct_cost_amt: 'DOUBLE', indirect_cost_amt: 'DOUBLE', project_title: 'VARCHAR',
    project_start_date: 'VARCHAR', project_end_date: 'VARCHAR', is_active: 'BOOLEAN'
  })
),
pi AS (
  SELECT p.* EXCLUDE (principal_investigators), unnest(p.principal_investigators) AS pi, len(p.principal_investigators) AS pi_count
  FROM proj p
  WHERE len(p.principal_investigators) > 0
),
flat AS (
  SELECT *,
    regexp_replace(upper(strip_accents(split_part(trim(replace(pi.first_name, '.', ' ')), ' ', 1))), '[^A-Z]', '', 'g') AS first_key,
    regexp_replace(upper(strip_accents(pi.last_name)), '[^A-Z]', '', 'g') AS last_key
  FROM pi
  -- RePORTER lists the same person twice on a handful of projects.
  QUALIFY row_number() OVER (PARTITION BY appl_id, pi.profile_id, pi.first_name, pi.last_name ORDER BY pi.is_contact_pi DESC) = 1
),
prov AS (
  SELECT npi, state, upper(trim(city)) AS city,
    regexp_replace(upper(strip_accents(split_part(trim(replace(first_name, '.', ' ')), ' ', 1))), '[^A-Z]', '', 'g') AS first_key,
    regexp_replace(upper(strip_accents(last_name)), '[^A-Z]', '', 'g') AS last_key,
    regexp_replace(upper(coalesce(credentials, '')), '[^A-Z ,/]', '', 'g') AS cred,
    taxonomy_code
  FROM read_parquet('{{parquet}}/providers.parquet')
  WHERE entity_type = 'I' AND first_name IS NOT NULL AND last_name IS NOT NULL AND state IS NOT NULL
),
uniq AS (
  SELECT state, first_key, last_key, any_value(npi) AS npi, any_value(city) AS city, any_value(cred) AS cred, any_value(taxonomy_code) AS taxonomy_code
  FROM prov
  WHERE length(first_key) >= 2 AND length(last_key) >= 2
  GROUP BY 1, 2, 3
  HAVING count(*) = 1
),
national AS (
  SELECT first_key, last_key, count(*) AS namesakes FROM prov GROUP BY 1, 2
),
linked AS (
  SELECT f.*, u.npi, n.namesakes,
    (upper(trim(f.organization.org_city)) = u.city) IS TRUE AS same_place,
    (regexp_matches(u.cred, '(^|[ ,/])(MD|DO|MBBS|PHD|PSYD|DDS|DMD|PHARMD|DPM|OD|DNP|SCD|DRPH|EDD)([ ,/]|$)')
      OR regexp_matches(coalesce(u.taxonomy_code, ''), '^(20|12|103T|1835|152W|213E)')) AS doctoral
  FROM flat f
  LEFT JOIN uniq u ON u.state = f.organization.org_state AND u.first_key = f.first_key AND u.last_key = f.last_key
    AND length(f.first_key) >= 2 AND length(f.last_key) >= 2
  LEFT JOIN national n ON n.first_key = f.first_key AND n.last_key = f.last_key
),
matched AS (
  SELECT *, CASE WHEN doctoral AND (same_place OR namesakes = 1) THEN npi END AS candidate FROM linked
),
person AS (
  SELECT pi.profile_id AS profile_id,
    CASE WHEN count(DISTINCT candidate) FILTER (WHERE same_place) = 1 THEN any_value(candidate) FILTER (WHERE same_place)
         WHEN count(DISTINCT candidate) = 1 THEN any_value(candidate) END AS person_npi
  FROM matched GROUP BY 1
)
SELECT
  row_number() OVER (ORDER BY fiscal_year, appl_id, pi.profile_id) AS id,
  appl_id AS application_id,
  CAST(fiscal_year AS SMALLINT) AS fiscal_year,
  project_num,
  core_project_num,
  activity_code,
  agency_ic_admin.abbreviation AS institute,
  nullif(trim(project_title), '') AS title,
  nullif(trim(organization.org_name), '') AS organization,
  nullif(trim(organization.org_city), '') AS org_city,
  CASE WHEN length(organization.org_state) = 2 THEN organization.org_state END AS state,
  CASE WHEN regexp_matches(organization.org_zipcode, '^[0-9]{5}') THEN left(organization.org_zipcode, 5) END AS zip5,
  nullif(trim(organization_type.name), '') AS organization_type,
  trim(regexp_replace(concat_ws(' ', pi.first_name, nullif(trim(pi.middle_name), ''), pi.last_name), ' +', ' ', 'g')) AS pi_name,
  pi.profile_id AS pi_profile_id,
  nullif(trim(pi.title), '') AS pi_title,
  coalesce(pi.is_contact_pi, false) AS is_contact_pi,
  CAST(pi_count AS SMALLINT) AS pi_count,
  subproject_id IS NOT NULL AS is_subproject,
  award_amount,
  direct_cost_amt AS direct_cost,
  indirect_cost_amt AS indirect_cost,
  CAST(try_strptime(left(project_start_date, 10), '%Y-%m-%d') AS DATE) AS project_start_date,
  CAST(try_strptime(left(project_end_date, 10), '%Y-%m-%d') AS DATE) AS project_end_date,
  CASE WHEN candidate = person_npi THEN candidate END AS npi,
  CASE WHEN candidate IS DISTINCT FROM person_npi OR candidate IS NULL THEN NULL WHEN same_place THEN 'high' ELSE 'medium' END AS match_confidence
FROM matched LEFT JOIN person ON person.profile_id IS NOT DISTINCT FROM pi.profile_id
