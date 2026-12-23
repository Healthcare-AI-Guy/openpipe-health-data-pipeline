-- HHS Office for Civil Rights breach portal: one row per reported breach of unsecured protected
-- health information that affected 500 or more individuals, since October 2009.
-- Event date: submission_date (the day the breach was reported to HHS, not the day it happened).
-- The raw file is the portal's CSV export of both tabs (pipeline/fetch/ocr-breaches.ts):
--   under_investigation  reported in the last 24 months and still open
--   archive              resolved, or older than 24 months; these carry OCR's written summary
-- The portal publishes no breach id, so id is a row number in a fixed order (it changes when the
-- file is reloaded). The entity is named as it reported itself; there is no NPI or CCN.
-- The header is replaced: two of the export's column names are Java object ids.
SELECT
  row_number() OVER (ORDER BY strptime(b.submitted, '%m/%d/%Y'), b.entity_name, b.state, b.individuals, b.breach_type, b.location, b.portal_tab, b.description) AS id,
  trim(b.entity_name) AS entity_name,
  CASE WHEN regexp_matches(b.state, '^[A-Z]{2}$') THEN b.state END AS state,
  CASE b.entity_type WHEN 'Healthcare Provider' THEN 'provider' WHEN 'Health Plan' THEN 'health_plan'
                     WHEN 'Business Associate' THEN 'business_associate' WHEN 'Healthcare Clearing House' THEN 'clearinghouse' END AS entity_type,
  TRY_CAST(b.individuals AS INTEGER) AS individuals_affected,
  CAST(try_strptime(b.submitted, '%m/%d/%Y') AS DATE) AS submission_date,
  nullif(trim(b.breach_type), '') AS breach_type,
  nullif(trim(b.location), '') AS breach_location,
  b.breach_type ILIKE '%Hacking%' AS hacking,
  b.business_associate = 'Yes' AS business_associate_involved,
  b.portal_tab AS status,
  nullif(trim(b.description), '') AS description
FROM read_csv(
  '{{raw}}/risk/ocr_breaches.csv',
  header = false, skip = 1, all_varchar = true, quote = '"', escape = '"',
  names = ['portal_tab', 'entity_name', 'state', 'entity_type', 'individuals', 'submitted', 'breach_type', 'location', 'business_associate', 'description']
) b
