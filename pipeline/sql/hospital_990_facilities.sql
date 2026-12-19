-- Hospital facilities listed in Schedule H Part V Section A of each nonprofit filer's latest Form 990, one row
-- per facility line, with the Section B community health needs assessment (CHNA) and billing answers.
-- ccn is the Medicare certification number, matched by the Philanthropia pipeline against the CMS hospital
-- enrollment list (main all-digit CCNs only): same state and ZIP plus street number and/or name, or same city
-- and a near-identical name. Ambiguous ties are left NULL. ccn_match says which rule matched.
-- One CCN can appear under two filers (a system parent and its subsidiary both list it) or for two campuses.
SELECT
  ein,
  CAST(tax_year AS SMALLINT) AS tax_year,
  row_key AS source_row,
  TRY_CAST(facility_line AS INTEGER) AS facility_line,
  facility_name,
  address,
  city,
  state,
  zip5,
  ccn,
  ccn_match_method AS ccn_match,
  state_license,
  subordinate_ein,
  website,
  general_medical_surgical,
  childrens,
  teaching,
  critical_access,
  research,
  er_24h,
  chna_year,
  chna_implementation_year,
  chna_url,
  sells_debt,
  legal_action_on_debt,
  fpg_free_pct,
  fpg_discount_pct
FROM read_parquet('{{raw}}/irs990/hospital_990_facilities.parquet')
WHERE facility_name IS NOT NULL
