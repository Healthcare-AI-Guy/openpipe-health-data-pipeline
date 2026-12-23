-- Group practices from the Revalidation Reassignment List: one row per group PAC ID.
SELECT
  CAST("Group PAC ID" AS BIGINT) AS group_pac_id,
  mode(trim("Group Legal Business Name") ORDER BY trim("Group Legal Business Name")) AS name,
  mode(CASE WHEN length("Group State Code") = 2 THEN "Group State Code" END ORDER BY "Group State Code") AS state,
  CAST(count(DISTINCT "Individual NPI") AS INTEGER) AS member_count,
  mode(nullif(trim("Individual Specialty Description"), '') ORDER BY trim("Individual Specialty Description")) AS top_specialty
FROM read_csv('{{raw}}/reassignment.csv', header = true, all_varchar = true)
WHERE "Group PAC ID" <> '' AND "Group Legal Business Name" <> ''
GROUP BY 1
