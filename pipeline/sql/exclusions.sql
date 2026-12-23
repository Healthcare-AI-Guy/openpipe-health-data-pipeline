-- HHS OIG List of Excluded Individuals/Entities (LEIE): one row per exclusion now in effect.
-- Anyone on it may not be paid by Medicare, Medicaid or another federal health program, and an
-- employer that bills those programs may not employ them. Event date: exclusion_date.
-- The file lists current exclusions only: a reinstated party is removed, not marked.
-- Not carried: date of birth, street address and the retired UPIN.
-- NPI is 0000000000 when OIG has none (most rows: the list predates NPIs and covers people who
-- never had one), which becomes NULL. The source has no row id, so id is a row number in a fixed
-- order (it changes when the file is reloaded).
SELECT
  row_number() OVER (ORDER BY e."EXCLDATE", e."STATE", e."LASTNAME", e."FIRSTNAME", e."MIDNAME", e."BUSNAME", e."EXCLTYPE", e."NPI", e."ZIP", e."ADDRESS", e."DOB", e."GENERAL", e."SPECIALTY") AS id,
  CASE WHEN nullif(trim(e."BUSNAME"), '') IS NOT NULL THEN 'organization' ELSE 'individual' END AS entity_type,
  coalesce(nullif(trim(e."BUSNAME"), ''), nullif(trim(concat_ws(' ', e."FIRSTNAME", e."MIDNAME", e."LASTNAME")), ''), 'UNKNOWN') AS name,
  nullif(trim(e."LASTNAME"), '') AS last_name,
  nullif(trim(e."FIRSTNAME"), '') AS first_name,
  nullif(trim(e."BUSNAME"), '') AS business_name,
  nullif(trim(e."GENERAL"), '') AS category,
  nullif(trim(e."SPECIALTY"), '') AS specialty,
  CASE WHEN regexp_matches(e."NPI", '^[1-9][0-9]{9}$') THEN e."NPI"::BIGINT END AS npi,
  nullif(trim(e."CITY"), '') AS city,
  CASE WHEN regexp_matches(e."STATE", '^[A-Z]{2}$') THEN e."STATE" END AS state,
  CASE WHEN regexp_matches(e."ZIP", '^[0-9]{5}') AND left(e."ZIP", 5) <> '00000' THEN left(e."ZIP", 5) END AS zip5,
  trim(e."EXCLTYPE") AS exclusion_type,
  CASE trim(e."EXCLTYPE")
    WHEN '1128a1' THEN 'Conviction of a program-related crime'
    WHEN '1128a2' THEN 'Conviction relating to patient abuse or neglect'
    WHEN '1128a3' THEN 'Felony conviction relating to health care fraud'
    WHEN '1128a4' THEN 'Felony conviction relating to a controlled substance'
    WHEN '1128b1' THEN 'Misdemeanor conviction relating to health care fraud'
    WHEN '1128b2' THEN 'Conviction relating to obstruction of an investigation or audit'
    WHEN '1128b3' THEN 'Misdemeanor conviction relating to a controlled substance'
    WHEN '1128b4' THEN 'License revocation, suspension or surrender'
    WHEN '1128b5' THEN 'Exclusion or suspension under a federal or state health care program'
    WHEN '1128b6' THEN 'Excessive charges or unnecessary services'
    WHEN '1128b7' THEN 'Fraud, kickbacks and other prohibited activities'
    WHEN '1128b8' THEN 'Entity controlled by a sanctioned individual'
    WHEN '1128b11' THEN 'Failure to supply payment information'
    WHEN '1128b12' THEN 'Failure to grant immediate access'
    WHEN '1128b14' THEN 'Default on a health education loan or scholarship obligation'
    WHEN '1128b15' THEN 'Individual controlling a sanctioned entity'
    WHEN '1128b16' THEN 'False statement or misrepresentation of material fact'
    WHEN '1128Aa' THEN 'Civil money penalty or assessment'
    WHEN '1156' THEN 'Failure to meet statutory obligations of practitioners and providers'
    WHEN '1160' THEN 'Failure to meet statutory obligations of practitioners and providers'
    WHEN 'BRCH CIA' THEN 'Breach of a corporate integrity agreement'
    WHEN 'BRCH SA' THEN 'Breach of a settlement agreement'
  END AS exclusion_basis,
  -- Section 1128(a) exclusions are mandatory (five-year minimum); the rest are at OIG's discretion.
  trim(e."EXCLTYPE") LIKE '1128a%' AS mandatory,
  CAST(try_strptime(nullif(e."EXCLDATE", '00000000'), '%Y%m%d') AS DATE) AS exclusion_date,
  CAST(try_strptime(nullif(e."WAIVERDATE", '00000000'), '%Y%m%d') AS DATE) AS waiver_date,
  nullif(trim(e."WVRSTATE"), '') AS waiver_state
FROM read_csv('{{raw}}/risk/leie.csv', header = true, all_varchar = true) e
