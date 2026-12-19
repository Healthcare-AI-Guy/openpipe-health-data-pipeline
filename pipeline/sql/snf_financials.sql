-- Skilled Nursing Facility Cost Report (CMS's curated extract of Medicare cost report form 2540-10),
-- five fiscal years. One row per facility CCN x fiscal year, same rules as hospital_financials:
-- fiscal_year is the federal fiscal year the cost reporting period begins in, and when a facility
-- filed more than one report in a year (a sale, usually) the one covering the most days is kept.
-- facility_id is the CCN, the same value as facilities.facility_id for nursing homes.
-- About 1.5% of rows in each CMS file carry a name and nothing else, not even dates; they are dropped.
WITH src AS (
  SELECT * FROM read_csv([
    '{{raw}}/cost/snf_2020.csv', '{{raw}}/cost/snf_2021.csv', '{{raw}}/cost/snf_2022.csv',
    '{{raw}}/cost/snf_2023.csv', '{{raw}}/cost/snf_2024.csv'
  ], header = true, all_varchar = true, union_by_name = true)
),
rpt AS (
  SELECT *,
    upper(lpad(trim("Provider CCN"), 6, '0')) AS facility_id,
    CAST(try_strptime("Fiscal Year Begin Date", '%m/%d/%Y') AS DATE) AS fy_begin,
    CAST(try_strptime("Fiscal Year End Date", '%m/%d/%Y') AS DATE) AS fy_end
  FROM src
  WHERE trim("Provider CCN") <> ''
),
dated AS (
  SELECT *,
    CAST(year(fy_begin + INTERVAL 3 MONTH) AS SMALLINT) AS fiscal_year,
    CAST(date_diff('day', fy_begin, fy_end) + 1 AS INTEGER) AS period_days
  FROM rpt
  WHERE fy_begin IS NOT NULL AND fy_end IS NOT NULL AND fy_end >= fy_begin
),
picked AS (
  SELECT *, CAST(count(*) OVER (PARTITION BY facility_id, fiscal_year) AS SMALLINT) AS reports_filed
  FROM dated
  QUALIFY row_number() OVER (PARTITION BY facility_id, fiscal_year ORDER BY period_days DESC, fy_end DESC, TRY_CAST(rpt_rec_num AS BIGINT) DESC) = 1
),
n AS (
  SELECT
    facility_id, fiscal_year, fy_begin, fy_end, period_days, reports_filed,
    nullif("Type of Control", '') AS control_type,
    -- A handful of reports carry bed days typed into the bed count (71,430 "beds"); no nursing home has 5,000.
    CASE WHEN TRY_CAST("Number of Beds" AS DOUBLE) < 5000 THEN CAST(TRY_CAST("Number of Beds" AS DOUBLE) AS INTEGER) END AS beds,
    CASE WHEN TRY_CAST("Number of Beds" AS DOUBLE) < 5000 THEN CAST(TRY_CAST("Total Bed Days Available" AS DOUBLE) AS INTEGER) END AS bed_days_available,
    CAST(TRY_CAST("Total Days Total" AS DOUBLE) AS INTEGER) AS total_days,
    CAST(TRY_CAST("Total Days Title XVIII" AS DOUBLE) AS INTEGER) AS medicare_days,
    CAST(TRY_CAST("Total Days Title XIX" AS DOUBLE) AS INTEGER) AS medicaid_days,
    CAST(TRY_CAST("Total Discharges Total" AS DOUBLE) AS INTEGER) AS total_discharges,
    CAST(TRY_CAST("Total Discharges Title XVIII" AS DOUBLE) AS INTEGER) AS medicare_discharges,
    TRY_CAST("Gross Revenue" AS DOUBLE) AS gross_patient_revenue,
    TRY_CAST("Net Patient Revenue" AS DOUBLE) AS net_patient_revenue,
    TRY_CAST("Less Total Operating Expense" AS DOUBLE) AS operating_expense,
    TRY_CAST("Total Other Income" AS DOUBLE) AS other_income,
    TRY_CAST("Net Income" AS DOUBLE) AS net_income,
    TRY_CAST("Total Costs" AS DOUBLE) AS total_costs,
    TRY_CAST("Total Salaries From Worksheet A" AS DOUBLE) AS total_salaries,
    TRY_CAST("Contract Labor" AS DOUBLE) AS contract_labor,
    TRY_CAST("Inpatient PPS Amount" AS DOUBLE) AS medicare_pps_payment,
    TRY_CAST("Allowable Bad Debts" AS DOUBLE) AS allowable_bad_debts,
    TRY_CAST("Cash on hand and in banks" AS DOUBLE) AS cash,
    TRY_CAST("Accounts Receivable" AS DOUBLE) AS accounts_receivable,
    TRY_CAST("Total Current Assets" AS DOUBLE) AS current_assets,
    TRY_CAST("Total Assets" AS DOUBLE) AS total_assets,
    TRY_CAST("Total current liabilities" AS DOUBLE) AS current_liabilities,
    TRY_CAST("Total liabilities" AS DOUBLE) AS total_liabilities,
    TRY_CAST("Total fund balances" AS DOUBLE) AS fund_balance
  FROM picked
)
SELECT
  facility_id, fiscal_year,
  fy_begin AS fiscal_year_begin, fy_end AS fiscal_year_end, period_days, reports_filed,
  control_type, beds, bed_days_available,
  total_days, medicare_days, medicaid_days, total_discharges, medicare_discharges,
  CASE WHEN total_days > 0 AND medicare_days <= total_days THEN round(medicare_days / total_days, 4) END AS medicare_day_share,
  CASE WHEN total_days > 0 AND medicaid_days <= total_days THEN round(medicaid_days / total_days, 4) END AS medicaid_day_share,
  CASE WHEN bed_days_available > 0 AND total_days <= bed_days_available THEN round(total_days / bed_days_available, 4) END AS occupancy_rate,
  gross_patient_revenue, net_patient_revenue, operating_expense, other_income, net_income,
  -- Same rule as hospital_financials: no margin unless 0 < operating expense <= 10 x net patient revenue.
  CASE WHEN net_patient_revenue > 0 AND operating_expense > 0 AND operating_expense <= 10 * net_patient_revenue
    THEN round((net_patient_revenue - operating_expense) / net_patient_revenue, 4) END AS operating_margin,
  total_costs, total_salaries, contract_labor, medicare_pps_payment, allowable_bad_debts,
  cash, accounts_receivable, current_assets, total_assets, current_liabilities, total_liabilities, fund_balance
FROM n
