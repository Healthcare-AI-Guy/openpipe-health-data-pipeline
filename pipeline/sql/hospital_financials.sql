-- Hospital Provider Cost Report (CMS's curated extract of Medicare cost report form 2552-10), five
-- fiscal years. One row per hospital CCN x fiscal year.
--   fiscal_year = the federal fiscal year (October to September) the cost reporting period BEGINS in,
--                 which is how CMS files the reports: the "2024" file holds periods starting
--                 2023-10-01 through 2024-09-30.
-- A hospital that changed hands or changed its year end files more than one report in a fiscal year
-- (about 1% of hospitals). The report covering the most days is kept and reports_filed says how many
-- there were; short stub periods would otherwise be read as a collapse in revenue.
-- Ratios are computed here so every reader gets the same definition:
--   operating_margin = (net patient revenue - operating expense) / net patient revenue   (worksheet G-3 line 5 / line 3)
--   both margins NULL unless 0 < operating expense <= 10 x net patient revenue, and total_margin
--   NULL outside -9 to 1 (see below)
--   total_margin     = net income / (net patient revenue + other income)                 (line 29 / (line 3 + line 25))
WITH src AS (
  SELECT * FROM read_csv([
    '{{raw}}/cost/hospital_2020.csv', '{{raw}}/cost/hospital_2021.csv', '{{raw}}/cost/hospital_2022.csv',
    '{{raw}}/cost/hospital_2023.csv', '{{raw}}/hospital_cost_report.csv'
  ], header = true, all_varchar = true, union_by_name = true)
),
rpt AS (
  SELECT *,
    upper(lpad(trim("Provider CCN"), 6, '0')) AS ccn,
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
  SELECT *, CAST(count(*) OVER (PARTITION BY ccn, fiscal_year) AS SMALLINT) AS reports_filed
  FROM dated
  QUALIFY row_number() OVER (PARTITION BY ccn, fiscal_year ORDER BY period_days DESC, fy_end DESC, TRY_CAST(rpt_rec_num AS BIGINT) DESC) = 1
),
n AS (
  SELECT
    ccn, fiscal_year, fy_begin, fy_end, period_days, reports_filed,
    nullif("Type of Control", '') AS control_type,
    nullif("CCN Facility Type", '') AS facility_type,
    -- Hand-keyed fields with a few impossible entries (1.6 million beds, 1.4 million employees at
    -- one hospital): hours or dollars typed into a count. No single CCN has 10,000 beds or 100,000 staff.
    CASE WHEN TRY_CAST("Number of Beds" AS DOUBLE) < 10000 THEN CAST(TRY_CAST("Number of Beds" AS DOUBLE) AS INTEGER) END AS beds,
    CASE WHEN TRY_CAST("Number of Beds" AS DOUBLE) < 10000 THEN CAST(TRY_CAST("Total Bed Days Available" AS DOUBLE) AS INTEGER) END AS bed_days_available,
    CASE WHEN TRY_CAST("FTE - Employees on Payroll" AS DOUBLE) < 100000 THEN TRY_CAST("FTE - Employees on Payroll" AS DOUBLE) END AS fte,
    TRY_CAST("Number of Interns and Residents (FTE)" AS DOUBLE) AS resident_fte,
    CAST(TRY_CAST("Total Days (V + XVIII + XIX + Unknown)" AS DOUBLE) AS INTEGER) AS total_days,
    CAST(TRY_CAST("Total Days Title XVIII" AS DOUBLE) AS INTEGER) AS medicare_days,
    CAST(TRY_CAST("Total Days Title XIX" AS DOUBLE) AS INTEGER) AS medicaid_days,
    CAST(TRY_CAST("Total Discharges (V + XVIII + XIX + Unknown)" AS DOUBLE) AS INTEGER) AS total_discharges,
    CAST(TRY_CAST("Total Discharges Title XVIII" AS DOUBLE) AS INTEGER) AS medicare_discharges,
    CAST(TRY_CAST("Total Discharges Title XIX" AS DOUBLE) AS INTEGER) AS medicaid_discharges,
    TRY_CAST("Inpatient Revenue" AS DOUBLE) AS inpatient_revenue,
    TRY_CAST("Outpatient Revenue" AS DOUBLE) AS outpatient_revenue,
    TRY_CAST("Total Patient Revenue" AS DOUBLE) AS gross_patient_revenue,
    TRY_CAST("Less Contractual Allowance and Discounts on Patients' Accounts" AS DOUBLE) AS contractual_allowances,
    TRY_CAST("Net Patient Revenue" AS DOUBLE) AS net_patient_revenue,
    TRY_CAST("Less Total Operating Expense" AS DOUBLE) AS operating_expense,
    TRY_CAST("Net Income from Service to Patients" AS DOUBLE) AS patient_service_income,
    TRY_CAST("Total Other Income" AS DOUBLE) AS other_income,
    TRY_CAST("Total Other Expenses" AS DOUBLE) AS other_expenses,
    TRY_CAST("Net Income" AS DOUBLE) AS net_income,
    TRY_CAST("Total Costs" AS DOUBLE) AS total_costs,
    TRY_CAST("Total Salaries From Worksheet A" AS DOUBLE) AS total_salaries,
    TRY_CAST("Contract Labor: Direct Patient Care" AS DOUBLE) AS contract_labor,
    TRY_CAST("Depreciation Cost" AS DOUBLE) AS depreciation,
    TRY_CAST("Cost of Charity Care" AS DOUBLE) AS charity_care_cost,
    TRY_CAST("Total Bad Debt Expense" AS DOUBLE) AS bad_debt_expense,
    TRY_CAST("Cost of Uncompensated Care" AS DOUBLE) AS uncompensated_care_cost,
    TRY_CAST("Net Revenue from Medicaid" AS DOUBLE) AS medicaid_net_revenue,
    TRY_CAST("Disproportionate Share Adjustment" AS DOUBLE) AS dsh_payment,
    TRY_CAST("Total IME Payment" AS DOUBLE) AS ime_payment,
    TRY_CAST("Cost To Charge Ratio" AS DOUBLE) AS cost_to_charge_ratio,
    TRY_CAST("Cash on Hand and in Banks" AS DOUBLE) AS cash,
    TRY_CAST("Temporary Investments" AS DOUBLE) AS temporary_investments,
    TRY_CAST("Accounts Receivable" AS DOUBLE) AS accounts_receivable,
    TRY_CAST("Total Current Assets" AS DOUBLE) AS current_assets,
    TRY_CAST("Total Assets" AS DOUBLE) AS total_assets,
    TRY_CAST("Total Current Liabilities" AS DOUBLE) AS current_liabilities,
    TRY_CAST("Total Long Term Liabilities" AS DOUBLE) AS long_term_liabilities,
    TRY_CAST("Total Liabilities" AS DOUBLE) AS total_liabilities,
    TRY_CAST("Total Fund Balances" AS DOUBLE) AS fund_balance
  FROM picked
)
SELECT
  ccn, fiscal_year,
  fy_begin AS fiscal_year_begin, fy_end AS fiscal_year_end, period_days, reports_filed,
  control_type, facility_type,
  beds, bed_days_available, fte, resident_fte,
  total_days, medicare_days, medicaid_days,
  total_discharges, medicare_discharges, medicaid_discharges,
  -- Shares are only meaningful when the part fits inside the whole; a few reports leave the total blank.
  CASE WHEN total_days > 0 AND medicare_days <= total_days THEN round(medicare_days / total_days, 4) END AS medicare_day_share,
  CASE WHEN total_days > 0 AND medicaid_days <= total_days THEN round(medicaid_days / total_days, 4) END AS medicaid_day_share,
  CASE WHEN bed_days_available > 0 AND total_days <= bed_days_available THEN round(total_days / bed_days_available, 4) END AS occupancy_rate,
  inpatient_revenue, outpatient_revenue, gross_patient_revenue, contractual_allowances,
  net_patient_revenue, operating_expense, patient_service_income, other_income, other_expenses, net_income,
  -- Margins only where patient revenue actually funds the place: operating expense above zero and at
  -- most ten times net patient revenue. Outside that the ratio is a keying error (negative expense,
  -- $1 of revenue) or a state psychiatric hospital run on appropriations, and one -158,901,702 swamps
  -- every sort and average.
  CASE WHEN net_patient_revenue > 0 AND operating_expense > 0 AND operating_expense <= 10 * net_patient_revenue
    THEN round((net_patient_revenue - operating_expense) / net_patient_revenue, 4) END AS operating_margin,
  -- total_margin gets the same -9 floor (and cannot exceed 1): a negative other_income that cancels
  -- patient revenue (912 rows have one) otherwise leaves a denominator near zero and a -1,678,116 margin.
  CASE WHEN net_patient_revenue > 0 AND operating_expense > 0 AND operating_expense <= 10 * net_patient_revenue
    AND net_patient_revenue + coalesce(other_income, 0) > 0
    AND net_income BETWEEN -9 * (net_patient_revenue + coalesce(other_income, 0)) AND net_patient_revenue + coalesce(other_income, 0)
    THEN round(net_income / (net_patient_revenue + coalesce(other_income, 0)), 4) END AS total_margin,
  total_costs, total_salaries, contract_labor, depreciation,
  charity_care_cost, bad_debt_expense, uncompensated_care_cost,
  medicaid_net_revenue, dsh_payment, ime_payment, cost_to_charge_ratio,
  cash, temporary_investments, accounts_receivable, current_assets, total_assets,
  current_liabilities, long_term_liabilities, total_liabilities, fund_balance,
  -- Days the hospital could run on cash and short-term investments at this period's cash spending rate.
  CASE WHEN operating_expense - coalesce(depreciation, 0) > 0 AND cash IS NOT NULL
    THEN round((cash + coalesce(temporary_investments, 0)) / ((operating_expense - coalesce(depreciation, 0)) / period_days), 1) END AS days_cash_on_hand
FROM n
