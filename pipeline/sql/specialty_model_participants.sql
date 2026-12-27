-- CMS Ambulatory Specialty Model: clinicians who must take part, one row per clinician, organization, cohort and
-- performance year. The file has a set of columns for each year from 2027 to 2031, blank until CMS fills it.
WITH years AS (
  SELECT *, unnest([
    {'year': 2027, 'participant': "ASM_CY27_PARTICIPANT", 'cbsa_code': "ASM_CY27_CBSA_CODE", 'cbsa_name': "ASM_CY27_CBSA_NAME", 'state': "ASM_CY27_SERVICE_LOCATION_STATE", 'specialty': "ASM_CY27_SPECIALTY", 'small': "ASM_CY27_SMALL_PRACTICE"},
    {'year': 2028, 'participant': "ASM_CY28_PARTICIPANT", 'cbsa_code': "ASM_CY28_CBSA_CODE", 'cbsa_name': "ASM_CY28_CBSA_NAME", 'state': "ASM_CY28_SERVICE_LOCATION_STATE", 'specialty': "ASM_CY28_SPECIALTY", 'small': "ASM_CY28_SMALL_PRACTICE"},
    {'year': 2029, 'participant': "ASM_CY29_PARTICIPANT", 'cbsa_code': "ASM_CY29_CBSA_CODE", 'cbsa_name': "ASM_CY29_CBSA_NAME", 'state': "ASM_CY29_SERVICE_LOCATION_STATE", 'specialty': "ASM_CY29_SPECIALTY", 'small': "ASM_CY29_SMALL_PRACTICE"},
    {'year': 2030, 'participant': "ASM_CY30_PARTICIPANT", 'cbsa_code': "ASM_CY30_CBSA_CODE", 'cbsa_name': "ASM_CY30_CBSA_NAME", 'state': "ASM_CY30_SERVICE_LOCATION_STATE", 'specialty': "ASM_CY30_SPECIALTY", 'small': "ASM_CY30_SMALL_PRACTICE"},
    {'year': 2031, 'participant': "ASM_CY31_PARTICIPANT", 'cbsa_code': "ASM_CY31_CBSA_CODE", 'cbsa_name': "ASM_CY31_CBSA_NAME", 'state': "ASM_CY31_SERVICE_LOCATION_STATE", 'specialty': "ASM_CY31_SPECIALTY", 'small': "ASM_CY31_SMALL_PRACTICE"}
  ]) AS y
  FROM read_csv('{{raw}}/asm_participants.csv', header = true, all_varchar = true)
)
SELECT CAST("NPI" AS BIGINT) AS npi, y.year::SMALLINT AS performance_year,
  trim("ASM_COHORT") AS cohort,
  trim("ORGANIZATION_LEGAL_NAME") AS organization,
  nullif(trim("FIRST_NAME"), '') AS first_name,
  nullif(trim("LAST_NAME"), '') AS last_name,
  regexp_replace(y.specialty, '^Physician/', '') AS specialty,
  y.state AS state,
  y.cbsa_code AS cbsa_code,
  y.cbsa_name AS cbsa_name,
  y.small = 'Yes' AS small_practice
FROM years
WHERE y.participant = 'Yes'
