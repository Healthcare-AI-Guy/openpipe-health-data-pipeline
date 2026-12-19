-- Hospital Service Area file: Medicare inpatient discharges, days and charges per hospital CCN x
-- the ZIP code the patient lives in, calendar year 2025. Fee-for-service AND Medicare Advantage.
-- CMS replaces any cell under 11 discharges with '*': 87% of the 1.18 million published pairs.
-- Those pairs carry no number, so they are left out; what remains is each hospital's ZIPs with 11
-- or more discharges.
-- Three figures are derived here, all over the published (unsuppressed) pairs only:
--   hospital_share  this ZIP's discharges / the hospital's published discharges   (where its patients come from)
--   zip_share       the hospital's discharges / the ZIP's published discharges    (its market share in the ZIP)
--   zip_rank        1 = the ZIP sending this hospital the most patients
WITH src AS (
  SELECT
    upper(lpad(trim(MEDICARE_PROV_NUM), 6, '0')) AS ccn,
    lpad(trim(ZIP_CD_OF_RESIDENCE), 5, '0') AS zip5,
    TRY_CAST(TOTAL_CASES AS INTEGER) AS discharges,
    TRY_CAST(TOTAL_DAYS_OF_CARE AS INTEGER) AS days,
    TRY_CAST(TOTAL_CHARGES AS DOUBLE) AS charges
  FROM read_csv('{{raw}}/hfin/hospital_service_area.csv', header = true, all_varchar = true)
  WHERE TRY_CAST(TOTAL_CASES AS INTEGER) IS NOT NULL
    AND trim(MEDICARE_PROV_NUM) <> ''
    AND regexp_matches(trim(ZIP_CD_OF_RESIDENCE), '^[0-9]{1,5}$')
)
SELECT
  ccn,
  zip5,
  CAST({{year}} AS SMALLINT) AS year,
  discharges,
  days,
  charges,
  round(discharges / sum(discharges) OVER (PARTITION BY ccn), 4) AS hospital_share,
  round(discharges / sum(discharges) OVER (PARTITION BY zip5), 4) AS zip_share,
  CAST(row_number() OVER (PARTITION BY ccn ORDER BY discharges DESC, zip5) AS INTEGER) AS zip_rank
FROM src
