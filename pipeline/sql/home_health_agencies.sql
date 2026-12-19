-- Home health agency detail from Care Compare "Home Health Care Agencies": services offered,
-- the quality star and the headline outcome measures. One row per agency in facilities that the
-- listing covers. '-' marks a figure CMS does not publish for the agency; it becomes NULL.
SELECT
  h."CMS Certification Number (CCN)" AS facility_id,
  h."Offers Nursing Care Services" = 'Yes' AS offers_nursing,
  h."Offers Physical Therapy Services" = 'Yes' AS offers_physical_therapy,
  h."Offers Occupational Therapy Services" = 'Yes' AS offers_occupational_therapy,
  h."Offers Speech Pathology Services" = 'Yes' AS offers_speech_pathology,
  h."Offers Medical Social Services" = 'Yes' AS offers_medical_social,
  h."Offers Home Health Aide Services" = 'Yes' AS offers_home_health_aide,
  TRY_CAST(h."Quality of patient care star rating" AS DOUBLE) AS quality_star_rating,
  TRY_CAST(h."How often the home health team began their patients' care in a timely manner" AS DOUBLE) AS timely_care_pct,
  TRY_CAST(h."How often patients got better at walking or moving around" AS DOUBLE) AS improved_walking_pct,
  TRY_CAST(h."How often patients got better at bathing" AS DOUBLE) AS improved_bathing_pct,
  TRY_CAST(h."DTC Risk-Standardized Rate" AS DOUBLE) AS discharge_to_community_rate,
  CASE WHEN h."DTC Performance Categorization" NOT IN ('-', 'Not Available', '') THEN h."DTC Performance Categorization" END AS discharge_to_community_category,
  TRY_CAST(h."PPR Risk-Standardized Rate" AS DOUBLE) AS preventable_readmission_rate,
  CASE WHEN h."PPR Performance Categorization" NOT IN ('-', 'Not Available', '') THEN h."PPR Performance Categorization" END AS preventable_readmission_category,
  TRY_CAST(h."PPH Risk-Standardized Rate" AS DOUBLE) AS preventable_hospitalization_rate,
  CASE WHEN h."PPH Performance Categorization" NOT IN ('-', 'Not Available', '') THEN h."PPH Performance Categorization" END AS preventable_hospitalization_category,
  TRY_CAST(h."How much Medicare spends on an episode of care at this agency, compared to Medicare spending across all agencies nationally" AS DOUBLE) AS medicare_spend_ratio,
  TRY_CAST(replace(h."No. of episodes to calc how much Medicare spends per episode of care at agency, compared to spending at all agencies (national)", ',', '') AS INTEGER) AS spend_episodes
FROM read_csv('{{raw}}/fac/hh_provider.csv', header = true, all_varchar = true) h
WHERE h."CMS Certification Number (CCN)" IN (
  SELECT facility_id FROM read_parquet('{{parquet}}/facilities.parquet') WHERE facility_type = 'home_health_agency'
)
