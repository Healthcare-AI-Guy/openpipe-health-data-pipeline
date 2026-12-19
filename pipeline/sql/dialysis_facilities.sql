-- Dialysis facility detail from Care Compare "Dialysis Facility - Listing by Facility": chain,
-- stations, modalities offered, patient counts and the outcome measures behind the star rating.
-- One row per dialysis facility in facilities that the listing covers. Blank figures are NULL.
SELECT
  d."CMS Certification Number (CCN)" AS facility_id,
  TRY_CAST(d."Network" AS SMALLINT) AS esrd_network,
  d."Chain Owned" = 'Yes' AS chain_owned,
  nullif(trim(d."Chain Organization"), '') AS chain_organization,
  CASE WHEN TRY_CAST(d."# of Dialysis Stations" AS INTEGER) <= 150 THEN TRY_CAST(d."# of Dialysis Stations" AS INTEGER) END AS stations,
  d."Late Shift" = 'Yes' AS late_shift,
  d."Offers in-center hemodialysis" = 'Yes' AS offers_in_center_hemodialysis,
  d."Offers peritoneal dialysis" = 'Yes' AS offers_peritoneal_dialysis,
  d."Offers home hemodialysis training" = 'Yes' AS offers_home_hemodialysis_training,
  TRY_CAST(d."Five Star" AS SMALLINT) AS five_star,
  TRY_CAST(d."Number of patients included in hospitalization summary" AS INTEGER) AS patients,
  TRY_CAST(d."Number of Patients included in survival summary" AS INTEGER) AS survival_patients,
  TRY_CAST(d."Mortality Rate (Facility)" AS DOUBLE) AS mortality_rate,
  nullif(d."Patient Survival Category Text", '') AS survival_category,
  TRY_CAST(d."Hospitalization Rate (Facility)" AS DOUBLE) AS hospitalization_rate,
  nullif(d."Patient hospitalization category text", '') AS hospitalization_category,
  TRY_CAST(d."Readmission Rate (Facility)" AS DOUBLE) AS readmission_rate,
  TRY_CAST(d."Transfusion Rate (Facility)" AS DOUBLE) AS transfusion_rate,
  TRY_CAST(d."Fistula Rate (Facility)" AS DOUBLE) AS fistula_rate,
  TRY_CAST(d."Percentage of Prevalent Patients Waitlisted for Kidney Transplant" AS DOUBLE) AS transplant_waitlist_pct,
  TRY_CAST(d."Number of adult HD patients with KT/V data" AS INTEGER) AS adult_hemodialysis_patients,
  TRY_CAST(d."Number of adult PD patients with KT/V data" AS INTEGER) AS adult_peritoneal_patients
FROM read_csv('{{raw}}/fac/dialysis_facility.csv', header = true, all_varchar = true) d
WHERE d."CMS Certification Number (CCN)" IN (
  SELECT facility_id FROM read_parquet('{{parquet}}/facilities.parquet') WHERE facility_type = 'dialysis_facility'
)
