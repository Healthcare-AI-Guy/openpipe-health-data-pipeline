-- Dashboard rollup: Medicare private-plan enrollment per state × parent company × plan category.
-- Built from the ma_enrollment_county and ma_plans Parquet. Suppressed county cells (10 or fewer enrollees) are not
-- in the sum; suppressed_cells counts them, so the true figure is between enrollment and enrollment + 10 × suppressed_cells.
SELECT
  e.state,
  coalesce(p.parent_organization, p.organization_name, 'Unknown') AS parent_organization,
  p.plan_category,
  CAST(count(DISTINCT e.contract_id) AS INTEGER) AS contracts,
  CAST(count(DISTINCT e.contract_id || '-' || e.plan_id) AS INTEGER) AS plans,
  CAST(sum(e.enrollment) AS INTEGER) AS enrollment,
  CAST(sum(e.enrollment) FILTER (p.is_snp) AS INTEGER) AS snp_enrollment,
  CAST(count(*) FILTER (e.enrollment IS NULL) AS INTEGER) AS suppressed_cells
FROM read_parquet('{{parquet}}/ma_enrollment_county.parquet') e
JOIN read_parquet('{{parquet}}/ma_plans.parquet') p ON p.contract_id = e.contract_id AND p.plan_id = e.plan_id
WHERE e.state IS NOT NULL
GROUP BY 1, 2, 3
