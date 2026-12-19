-- Doctors and Clinicians "Facility Affiliation Data": which clinician works at which facility.
-- One row per clinician × facility. The file repeats a handful of pairs; they are collapsed.
-- Names are dropped on purpose: providers and medicare_provider already carry them, keyed by npi.
SELECT
  CAST("NPI" AS BIGINT) AS npi,
  upper(trim("Facility Affiliations Certification Number")) AS ccn,
  any_value(nullif(trim(facility_type), '')) AS facility_type,
  -- Units inside a hospital (inpatient rehab "T" units, nursing-home "Z" swing beds) name the parent hospital here.
  any_value(upper(nullif(trim("Facility Type Certification Number"), ''))) AS parent_ccn
FROM read_csv('{{raw}}/facility_affiliation.csv', header = true, all_varchar = true)
WHERE TRY_CAST("NPI" AS BIGINT) IS NOT NULL
  AND length(trim("Facility Affiliations Certification Number")) = 6
GROUP BY 1, 2
