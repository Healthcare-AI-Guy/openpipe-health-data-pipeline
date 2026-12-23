-- Certified health IT each hospital attested to for the Medicare Promoting Interoperability program.
-- Source, up to its newest year: ONC's published join of the CMS attestation file (one CEHRT ID per hospital and program year)
-- to the Certified Health IT Product List. One row per hospital × program year × developer × product;
-- the file's one-row-per-certified-version detail is collapsed into `listings`.
-- Hospitals with no CEHRT ID on file have no decodable product and are left out.
WITH src AS (
  SELECT
    upper(lpad(trim("Facility.ID"), 6, '0')) AS ccn,
    CAST(TRY_CAST(year AS INTEGER) AS SMALLINT) AS year,
    trim(developer_name) AS developer,
    trim(product_name) AS product,
    chpl_id,
    nullif(trim("CEHRT.ID"), '') AS cehrt_id
  FROM read_csv('{{raw}}/onc_pi_chpl.csv', header = true, all_varchar = true)
  WHERE nullif(trim(developer_name), '') IS NOT NULL AND nullif(trim(product_name), '') IS NOT NULL
    AND trim("Facility.ID") <> '' AND TRY_CAST(year AS INTEGER) IS NOT NULL
),
-- Years ONC has not published yet, decoded by us from CMS's file (pipeline/fetch/hospital-cehrt.ts).
newer AS (
  SELECT ccn, CAST(year AS SMALLINT) AS year, trim(developer) AS developer, trim(product) AS product, chpl_id, cehrt_id
  FROM read_csv('{{raw}}/pi_hospital/products.csv', header = true, all_varchar = true)
  WHERE CAST(year AS SMALLINT) > (SELECT max(year) FROM src)
),
attested AS (SELECT * FROM src UNION ALL SELECT * FROM newer)
SELECT
  ccn,
  year,
  -- Short vendor label people search by. CHPL lists the legal developer name, which hides "Cerner"
  -- behind "Oracle Health" and "Allscripts" behind "Altera".
  CASE
    WHEN developer ILIKE 'Epic Systems%' THEN 'Epic'
    WHEN developer ILIKE 'Oracle Health%' OR developer ILIKE 'Cerner%' THEN 'Oracle Health (Cerner)'
    WHEN developer ILIKE '%MEDITECH%' THEN 'MEDITECH'
    WHEN developer ILIKE 'TruBridge%' OR developer ILIKE 'CPSI%' OR developer ILIKE 'Evident%' THEN 'TruBridge (CPSI)'
    WHEN developer ILIKE 'Altera%' OR developer ILIKE 'Allscripts%' THEN 'Altera (Allscripts)'
    WHEN developer ILIKE 'MEDHOST%' THEN 'MEDHOST'
    WHEN developer ILIKE 'athenahealth%' THEN 'athenahealth'
    WHEN developer ILIKE 'Indian Health Service%' THEN 'Indian Health Service (RPMS)'
    ELSE developer
  END AS vendor,
  developer,
  product,
  -- True for the product that is the hospital's inpatient EHR itself, as opposed to the modules,
  -- portals, registries, messaging and quality-reporting tools attested alongside it.
  regexp_matches(product,
    '(EpicCare Inpatient|Millennium \(Clinical\)|Soarian Clinicals|Core HCIS|Sunrise Acute Care|Paragon.*(Hospitals|Denali)|^Paragon® EHR$|^CliniComp\|EHR$|^BESTCare$|MEDHOST Enterprise - Clinicals|^TruBridge EHR$|^Centriq$|athenaClinicals for Hospitals|Resource and Patient Management System|ChartAccess|^Azalea EHR$|^Evolution EHR$|^Medici$|^PULSE$|Amrita Hospital Information System|^WebHIS$|^Online Medical Record$|Tenzing VistA|^iCare EHR$|^HCS eMR$|Empower Inpatient|^ClinNext|^OpenEMR$|smartEMR|Health Management System$|^BOLT$)',
    'i') AS is_core_ehr,
  CAST(count(DISTINCT chpl_id) AS INTEGER) AS listings,
  any_value(cehrt_id) AS cehrt_id
FROM attested
GROUP BY ccn, year, developer, product
