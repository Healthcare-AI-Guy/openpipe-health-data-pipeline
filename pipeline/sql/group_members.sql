-- Clinician → group practice links.
SELECT
  CAST("Group PAC ID" AS BIGINT) AS group_pac_id,
  CAST("Individual NPI" AS BIGINT) AS npi,
  any_value(nullif(trim("Individual Specialty Description"), '')) AS specialty
FROM read_csv('{{raw}}/reassignment.csv', header = true, all_varchar = true)
WHERE "Group PAC ID" <> '' AND "Group Legal Business Name" <> '' AND TRY_CAST("Individual NPI" AS BIGINT) IS NOT NULL
GROUP BY 1, 2
