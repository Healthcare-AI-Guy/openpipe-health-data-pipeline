-- CMS Revalidation Due Date List: one row per Medicare enrollment and NPI. An organization's enrollment can cover
-- several NPIs, and an NPI can have several enrollments with different dates. A blank due date is not yet set.
SELECT "Enrollment ID" AS enrollment_id,
  CAST("National Provider Identifier" AS BIGINT) AS npi,
  nullif(trim("First Name"), '') AS first_name,
  nullif(trim("Last Name"), '') AS last_name,
  nullif(trim("Organization Name"), '') AS org_name,
  "Enrollment State Code" AS state,
  "Provider Type Text" AS enrollment_type,
  nullif(trim("Enrollment Specialty"), '') AS specialty,
  CAST(try_strptime(coalesce(nullif("Adjusted Due Date", ''), "Revalidation Due Date"), '%m/%d/%Y') AS DATE) AS due_date,
  CAST("Individual Total Reassign To" AS INTEGER) AS reassigned_to,
  CAST("Receiving Benefits Reassignment" AS INTEGER) AS reassignments_received
FROM read_csv('{{raw}}/revalidation_base.csv', header = true, all_varchar = true)
WHERE valid_npi(TRY_CAST("National Provider Identifier" AS BIGINT))
