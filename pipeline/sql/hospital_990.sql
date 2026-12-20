-- Nonprofit hospitals' IRS Form 990 with Schedule H: one row per filing organisation (EIN) per fiscal year.
-- Source: hospital_990.parquet from the Philanthropia 990 pipeline (pipeline/fetch/irs990-hospitals.ts), which
-- parsed every IRS e-file batch and kept one filing per organisation and tax year (amended returns win).
-- tax_year is the IRS's: the calendar year the organisation's fiscal year BEGINS in (a July 2023 to June 2024
-- year is tax_year 2023). period_end is the exact last day. One filing per EIN and tax_year.
-- investment_income = Part VIII investment income + bond-proceeds income + net gain on sales of assets.
-- operating_margin = (surplus - investment_income) / (revenue - investment_income).
-- days_cash_on_hand = (cash + savings + publicly traded securities) / ((expenses - depreciation) / 365).
SELECT
  ein,
  CAST(tax_year AS SMALLINT) AS tax_year,
  try_strptime(tax_period_end, '%Y-%m-%d')::DATE AS period_end,
  name,
  CAST(revenue AS BIGINT) AS revenue,
  CAST(expenses AS BIGINT) AS expenses,
  CAST(surplus AS BIGINT) AS surplus,
  CAST(investment_total AS BIGINT) AS investment_income,
  round(operating_margin, 4) AS operating_margin,
  round(total_margin, 4) AS total_margin,
  round(days_cash_on_hand, 1) AS days_cash_on_hand,
  CAST(total_assets_eoy AS BIGINT) AS total_assets,
  CAST(liabilities_eoy AS BIGINT) AS liabilities,
  CAST(net_assets_eoy AS BIGINT) AS net_assets,
  CAST(cash_and_savings_eoy AS BIGINT) AS cash_and_savings,
  traded_securities_eoy AS traded_securities,
  depreciation,
  CAST(employees AS INTEGER) AS employees,
  CAST(officer_comp AS BIGINT) AS officer_comp,
  community_benefit_net,
  round(community_benefit_share, 4) AS community_benefit_share,
  charity_care_net,
  round(charity_care_share, 4) AS charity_care_share,
  medicaid_shortfall_net,
  other_means_tested_net,
  health_services_net,
  health_professions_ed_net,
  subsidized_services_net,
  research_net,
  cash_in_kind_net,
  community_building_net,
  bad_debt,
  medicare_surplus,
  CASE
    WHEN free_care_fpg_100 THEN '100' WHEN free_care_fpg_150 THEN '150' WHEN free_care_fpg_200 THEN '200'
    ELSE nullif(regexp_replace(free_care_fpg_other, '[^0-9]', '', 'g'), '')
  END AS free_care_fpg_pct,
  fap_written AS has_written_fap
FROM read_parquet('{{raw}}/irs990/hospital_990.parquet')
WHERE tax_year IS NOT NULL
QUALIFY row_number() OVER (PARTITION BY ein, tax_year ORDER BY tax_period_end DESC) = 1
UNION ALL BY NAME
SELECT ein, tax_year, period_end, name,
  revenue::BIGINT AS revenue, expenses::BIGINT AS expenses, surplus::BIGINT AS surplus,
  CASE WHEN revenue > 0 THEN round(surplus / revenue, 4) END AS total_margin,
  total_assets_eoy::BIGINT AS total_assets, liabilities_eoy::BIGINT AS liabilities, net_assets_eoy::BIGINT AS net_assets,
  cash_and_savings_eoy::BIGINT AS cash_and_savings, employees::INTEGER AS employees, officer_comp::BIGINT AS officer_comp
FROM read_parquet('{{raw}}/irs990/hospital_990_filings.parquet')
WHERE NOT has_schedule_h
