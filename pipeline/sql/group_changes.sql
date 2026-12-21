WITH links AS (
  SELECT CAST("Individual NPI" AS BIGINT) AS npi, CAST("Group PAC ID" AS BIGINT) AS group_pac_id,
    CASE WHEN filename LIKE '%10.csv' THEN DATE '{{month_1}}' WHEN filename LIKE '%11.csv' THEN DATE '{{month_2}}' ELSE DATE '{{month_3}}' END AS snapshot,
    trim("Group Legal Business Name") AS name
  FROM read_csv(['{{raw}}/reassignment_10.csv', '{{raw}}/reassignment_11.csv', '{{raw}}/reassignment.csv'], header=true, all_varchar=true, filename=true)
  WHERE "Record Type" = 'Reassignment' AND "Group PAC ID" <> '' AND "Group Legal Business Name" <> '' AND valid_npi(try_cast("Individual NPI" AS BIGINT))
), history AS (
  SELECT npi, group_pac_id, max(name) FILTER (WHERE snapshot=DATE '{{month_1}}') AS first_name,
    max(name) FILTER (WHERE snapshot=DATE '{{month_2}}') AS middle_name,
    max(name) FILTER (WHERE snapshot=DATE '{{month_3}}') AS last_name
  FROM links GROUP BY npi, group_pac_id
)
SELECT npi, group_pac_id, as_of, CASE WHEN after_name IS NULL THEN 'removed' ELSE 'added' END AS change_type,
  coalesce(after_name, before_name) AS group_name
FROM history, LATERAL (VALUES (DATE '{{month_2}}', first_name, middle_name), (DATE '{{month_3}}', middle_name, last_name)) AS delta(as_of, before_name, after_name)
WHERE (before_name IS NULL) <> (after_name IS NULL)
