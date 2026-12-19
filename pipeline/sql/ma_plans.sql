-- CMS Monthly Enrollment by Contract/Plan/State/County (CPSC), contract file: every Medicare private plan
-- (Medicare Advantage, cost, PACE and stand-alone Part D) with its organization and parent company.
-- Enrollment per plan is the sum of its county rows; counties with 10 or fewer enrollees are withheld by CMS and
-- are not in the sum (suppressed_counties counts them).
WITH enr AS (
  SELECT "Contract Number" AS contract_id, "Plan ID" AS plan_id,
    CAST(sum(TRY_CAST(nullif("Enrollment", '*') AS BIGINT)) AS INTEGER) AS enrollment,
    CAST(count(*) FILTER (TRY_CAST(nullif("Enrollment", '*') AS BIGINT) IS NOT NULL) AS INTEGER) AS counties,
    CAST(count(*) FILTER (TRY_CAST(nullif("Enrollment", '*') AS BIGINT) IS NULL) AS INTEGER) AS suppressed_counties
  FROM read_csv('{{raw}}/ma_cpsc/enrollment.csv', header = true, all_varchar = true, encoding = 'windows-1252')
  GROUP BY 1, 2
)
SELECT
  c."Contract ID" AS contract_id,
  nullif(c."Plan ID", '') AS plan_id,
  CASE
    WHEN c."Organization Type" IN ('Medicare Prescription Drug Plan', 'Employer/Union Only Direct Contract PDP') THEN 'PDP'
    WHEN c."Organization Type" IN ('Local CCP', 'Regional CCP', 'MSA', 'PFFS') THEN 'MA'
    ELSE 'OTHER'
  END AS plan_category,
  nullif(trim(c."Organization Type"), '') AS organization_type,
  nullif(trim(c."Plan Type"), '') AS plan_type,
  c."Offers Part D" = 'Yes' AS offers_part_d,
  c."SNP Plan" = 'Yes' AS is_snp,
  c."EGHP" = 'Yes' AS is_employer_plan,
  nullif(trim(c."Organization Name"), '') AS organization_name,
  nullif(trim(c."Organization Marketing Name"), '') AS marketing_name,
  nullif(trim(c."Plan Name"), '') AS plan_name,
  nullif(trim(c."Parent Organization"), '') AS parent_organization,
  CAST(try_strptime(c."Contract Effective Date", '%m/%d/%Y') AS DATE) AS contract_effective_date,
  enr.enrollment,
  coalesce(enr.counties, 0) AS counties,
  coalesce(enr.suppressed_counties, 0) AS suppressed_counties
FROM read_csv('{{raw}}/ma_cpsc/contract.csv', header = true, all_varchar = true, encoding = 'windows-1252') c
LEFT JOIN enr ON enr.contract_id = c."Contract ID" AND enr.plan_id = c."Plan ID"
