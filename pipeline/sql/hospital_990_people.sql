-- Form 990 Part VII Section A of nonprofit hospitals (Schedule H filers): officers, directors, trustees, key
-- employees and the five highest-paid employees, one row per person listed per filing. Names and titles are
-- exactly as filed (some filers append the title to the name). Pay is the filer's fiscal year:
--   pay_from_org      column D, reportable compensation from the organisation (W-2 box 5 / 1099)
--   pay_from_related  column E, from related organisations (system parent or affiliates)
--   other_pay         column F, other compensation (deferred pay, benefits)
SELECT
  ein,
  CAST(tax_year AS SMALLINT) AS tax_year,
  row_key AS source_row,
  person_name,
  title,
  is_trustee,
  is_officer,
  is_key_employee,
  is_highest_paid,
  is_former,
  hours_per_week,
  pay_from_org,
  pay_from_related,
  other_pay,
  coalesce(pay_from_org, 0) + coalesce(pay_from_related, 0) + coalesce(other_pay, 0) AS total_pay
FROM read_parquet('{{raw}}/irs990/hospital_990_people.parquet')
WHERE tax_year IS NOT NULL AND person_name IS NOT NULL
