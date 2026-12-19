-- Pending Initial Logging and Tracking (L&T): clinicians whose initial Medicare enrollment application is with a
-- Medicare contractor and not yet approved. CMS publishes two weekly lists, physicians and non-physician
-- practitioners, each with three columns: NPI, LAST_NAME, FIRST_NAME. Nothing else: no date, no state, no specialty.
--
-- specialty, city, state and enumeration_date are ours, joined from the NPI registry (providers) on NPI. A listed NPI
-- that is not in our registry snapshot is kept, with those columns NULL and in_registry = false.
-- The file has no per-row date. as_of is the day CMS released the list ({{released}}), not the day anyone applied.
-- An NPI can be on both lists (28 are); it keeps one row per list.
WITH listed AS (
  SELECT TRY_CAST(trim("NPI") AS BIGINT) AS npi, 'physician' AS provider_class,
    nullif(trim("LAST_NAME"), '') AS last_name, nullif(trim("FIRST_NAME"), '') AS first_name
  FROM read_csv('{{raw}}/signals/pending_physicians.csv', header = true, all_varchar = true)
  UNION ALL
  SELECT TRY_CAST(trim("NPI") AS BIGINT), 'non_physician',
    nullif(trim("LAST_NAME"), ''), nullif(trim("FIRST_NAME"), '')
  FROM read_csv('{{raw}}/signals/pending_non_physicians.csv', header = true, all_varchar = true)
),
dedup AS (
  SELECT * FROM listed
  WHERE npi IS NOT NULL
  QUALIFY row_number() OVER (PARTITION BY npi, provider_class ORDER BY last_name, first_name) = 1
),
billed AS (
  SELECT DISTINCT npi FROM read_parquet('{{parquet}}/medicare_provider.parquet')
)
SELECT
  d.npi,
  d.provider_class,
  d.last_name,
  d.first_name,
  p.npi IS NOT NULL AS in_registry,
  p.specialty,
  p.city,
  p.state,
  p.enumeration_date,
  b.npi IS NOT NULL AS billed_medicare,
  CAST('{{released}}' AS DATE) AS as_of
FROM dedup d
LEFT JOIN read_parquet('{{parquet}}/providers.parquet') p ON p.npi = d.npi
LEFT JOIN billed b ON b.npi = d.npi
