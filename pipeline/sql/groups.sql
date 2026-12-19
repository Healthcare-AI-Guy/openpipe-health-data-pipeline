-- Group practices from the Revalidation Reassignment List: one row per group PAC ID.
SELECT
  CAST("Group PAC ID" AS BIGINT) AS group_pac_id,
  any_value(trim("Group Legal Business Name")) AS name,
  any_value(CASE WHEN length("Group State Code") = 2 THEN "Group State Code" END) AS state,
  CAST(count(DISTINCT "Individual NPI") AS INTEGER) AS member_count,
  mode(nullif(trim("Individual Specialty Description"), '')) AS top_specialty
FROM read_csv('{{raw}}/reassignment.csv', header = true, all_varchar = true)
WHERE "Group PAC ID" <> '' AND "Group Legal Business Name" <> ''
GROUP BY 1
