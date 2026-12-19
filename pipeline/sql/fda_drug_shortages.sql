-- FDA Drug Shortages (openFDA bulk export).
-- Normalizes hyphenated package NDCs (4-4-2, 5-3-2, 5-4-1) into standard 11-digit NDCs so
-- shortage rows join directly to medicaid_drug_state.ndc.
WITH parsed AS (
  SELECT
    nullif(trim(package_ndc), '') AS package_ndc,
    CASE
      WHEN package_ndc LIKE '%-%-%' THEN
        lpad(split_part(trim(package_ndc), '-', 1), 5, '0') ||
        lpad(split_part(trim(package_ndc), '-', 2), 4, '0') ||
        lpad(split_part(trim(package_ndc), '-', 3), 2, '0')
    END AS ndc_raw,
    nullif(trim(generic_name), '') AS generic_name,
    nullif(trim(brand_name), '') AS brand_name,
    nullif(trim(company_name), '') AS company_name,
    nullif(trim(status), '') AS status,
    nullif(trim(dosage_form), '') AS dosage_form,
    nullif(trim(presentation), '') AS presentation,
    nullif(trim(therapeutic_category), '') AS therapeutic_category,
    nullif(trim(shortage_reason), '') AS shortage_reason,
    nullif(trim(related_info), '') AS related_info,
    nullif(trim(availability), '') AS availability,
    nullif(trim(update_type), '') AS update_type,
    nullif(upper(trim(application_number)), '') AS application_number,
    TRY_STRPTIME(nullif(trim(initial_posting_date), ''), '%m/%d/%Y')::DATE AS initial_posting_date,
    TRY_STRPTIME(nullif(trim(update_date), ''), '%m/%d/%Y')::DATE AS update_date,
    TRY_STRPTIME(nullif(trim(discontinued_date), ''), '%m/%d/%Y')::DATE AS discontinued_date
  FROM read_ndjson('{{raw}}/fda/drug_shortages.ndjson')
)
SELECT
  row_number() OVER (ORDER BY update_date DESC NULLS LAST, generic_name NULLS LAST, package_ndc NULLS LAST, company_name NULLS LAST)::INTEGER AS id,
  package_ndc,
  CASE WHEN length(ndc_raw) = 11 AND ndc_raw ~ '^[0-9]{11}$' THEN ndc_raw END AS ndc,
  generic_name,
  brand_name,
  company_name,
  status,
  dosage_form,
  presentation,
  therapeutic_category,
  shortage_reason,
  related_info,
  availability,
  update_type,
  application_number,
  initial_posting_date,
  update_date,
  discontinued_date
FROM parsed
