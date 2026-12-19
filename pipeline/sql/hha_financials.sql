-- Home Health Agency Cost Report (CMS's curated extract of the Medicare home health cost report,
-- form 1728), five fiscal years. One row per agency CCN x fiscal year, same rules as
-- hospital_financials: fiscal_year is the federal fiscal year the cost reporting period begins in,
-- and the report covering the most days wins when an agency filed more than one.
-- facility_id is the CCN, the same value as facilities.facility_id for home health agencies.
-- About a third of agencies file a low-utilization report with identity and dates but no figures;
-- they are kept (the agency did file) with every measure NULL.
WITH src AS (
  SELECT * FROM read_csv([
    '{{raw}}/cost/hha_2020.csv', '{{raw}}/cost/hha_2021.csv', '{{raw}}/cost/hha_2022.csv',
    '{{raw}}/cost/hha_2023.csv', '{{raw}}/cost/hha_2024.csv'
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
    nullif(upper(trim("HHA-based Hospice Provider CCN")), '') AS hospice_ccn,
    CAST(TRY_CAST("Total, Total Visits" AS DOUBLE) AS INTEGER) AS total_visits,
    CAST(TRY_CAST("Total, Medicare Title XVIII Visits" AS DOUBLE) AS INTEGER) AS medicare_visits,
    CAST(TRY_CAST("Total, Medicaid Title XIX Visits" AS DOUBLE) AS INTEGER) AS medicaid_visits,
    TRY_CAST("Gross Patient Revenues Total" AS DOUBLE) AS gross_patient_revenue,
    TRY_CAST("Net Patient Revenues (line 1 minus line 2) Total" AS DOUBLE) AS net_patient_revenue,
    TRY_CAST("Net Patient Revenues (line 1 minus line 2) XVIII Medicare" AS DOUBLE) AS medicare_net_revenue,
    TRY_CAST("Net Patient Revenues (line 1 minus line 2) XIX Medicaid" AS DOUBLE) AS medicaid_net_revenue,
    TRY_CAST("Less Total Operating Expenses (sum of lines 4 through 16)" AS DOUBLE) AS operating_expense,
    TRY_CAST("Total Other Income (sum of lines 19 through 31)" AS DOUBLE) AS other_income,
    TRY_CAST("Net Income or Loss for the period (line 18 plus line 32)" AS DOUBLE) AS net_income,
    TRY_CAST("Total Cost" AS DOUBLE) AS total_visit_cost,
    TRY_CAST("Cash on Hand and in Banks" AS DOUBLE) AS cash,
    TRY_CAST("Accounts Receivable" AS DOUBLE) AS accounts_receivable,
    TRY_CAST("Total Current Assets" AS DOUBLE) AS current_assets,
    TRY_CAST("Total Assets" AS DOUBLE) AS total_assets,
    TRY_CAST("Total Current Liabilities" AS DOUBLE) AS current_liabilities,
    TRY_CAST("Total Liabilities" AS DOUBLE) AS total_liabilities,
    TRY_CAST("Fund Balance" AS DOUBLE) AS fund_balance
  FROM picked
)
SELECT
  facility_id, fiscal_year,
  fy_begin AS fiscal_year_begin, fy_end AS fiscal_year_end, period_days, reports_filed,
  control_type, hospice_ccn,
  total_visits, medicare_visits, medicaid_visits,
  CASE WHEN total_visits > 0 AND medicare_visits <= total_visits THEN round(medicare_visits / total_visits, 4) END AS medicare_visit_share,
  gross_patient_revenue, net_patient_revenue, medicare_net_revenue, medicaid_net_revenue,
  operating_expense, other_income, net_income,
  -- Same rule as hospital_financials: no margin unless 0 < operating expense <= 10 x net patient revenue.
  CASE WHEN net_patient_revenue > 0 AND operating_expense > 0 AND operating_expense <= 10 * net_patient_revenue
    THEN round((net_patient_revenue - operating_expense) / net_patient_revenue, 4) END AS operating_margin,
  total_visit_cost,
  cash, accounts_receivable, current_assets, total_assets, current_liabilities, total_liabilities, fund_balance
FROM n
