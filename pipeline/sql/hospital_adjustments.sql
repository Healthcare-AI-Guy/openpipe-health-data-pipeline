-- Medicare pay-for-performance adjustments per hospital. One row per hospital CCN x program x fiscal year.
--   HAC  Hospital-Acquired Condition Reduction Program, FY 2026 (Care Compare). The worst-scoring
--        quarter of hospitals lose 1% of all inpatient payments for the year: adjustment_factor 0.99.
--        score = Total HAC Score (a weighted z-score; HIGHER is WORSE).
--   VBP  Hospital Value-Based Purchasing. score = Total Performance Score, 0 to 100, HIGHER is
--        BETTER (Care Compare, FY 2026). adjustment_factor = the actual factor applied to base
--        DRG payments (IPPS Table 16B): 2% is withheld from every hospital and earned back by score,
--        so below 1 is a net cut and above 1 a net bonus. FY 2027 factors are published; FY 2027
--        scores are not yet, so those rows have a factor and no score.
-- The Hospital Readmissions Reduction Program (HRRP) is not here; it has its own table.
WITH hac AS (
  SELECT
    upper(lpad(trim("Facility ID"), 6, '0')) AS ccn,
    'HAC' AS program,
    CAST(TRY_CAST("Fiscal Year" AS INTEGER) AS SMALLINT) AS fiscal_year,
    TRY_CAST("Total HAC Score" AS DOUBLE) AS score,
    CASE trim("Payment Reduction") WHEN 'Yes' THEN true WHEN 'No' THEN false END AS penalized
  FROM read_csv('{{raw}}/hfin/hac_fy2026.csv', header = true, all_varchar = true)
  WHERE trim("Facility ID") <> ''
),
tps AS (
  SELECT
    upper(lpad(trim("Facility ID"), 6, '0')) AS ccn,
    CAST(TRY_CAST("Fiscal Year" AS INTEGER) AS SMALLINT) AS fiscal_year,
    TRY_CAST("Total Performance Score" AS DOUBLE) AS score,
    TRY_CAST("Weighted Normalized Clinical Outcomes Domain Score" AS DOUBLE) AS clinical,
    TRY_CAST("Weighted Person And Community Engagement Domain Score" AS DOUBLE) AS person,
    TRY_CAST("Weighted Safety Domain Score" AS DOUBLE) AS safety,
    TRY_CAST("Weighted Efficiency And Cost Reduction Domain Score" AS DOUBLE) AS efficiency
  FROM read_csv('{{raw}}/hfin/hvbp_tps.csv', header = true, all_varchar = true)
  WHERE trim("Facility ID") <> ''
),
-- Table 16B is a title line, a header line, the rows, then footnotes; the two years differ in
-- trailing empty columns, so the layout is declared rather than sniffed.
factors AS (
  SELECT upper(trim(ccn)) AS ccn, CAST(2026 AS SMALLINT) AS fiscal_year, TRY_CAST(factor AS DOUBLE) AS factor
  FROM read_csv('{{raw}}/hfin/vbp_factors_fy2026.txt', auto_detect = false, delim = '\t', quote = '', escape = '', header = false,
    skip = 2, null_padding = true, strict_mode = false,
    columns = {'ccn': 'VARCHAR', 'factor': 'VARCHAR', 'c3': 'VARCHAR', 'c4': 'VARCHAR', 'c5': 'VARCHAR', 'c6': 'VARCHAR'})
  UNION ALL
  SELECT upper(trim(ccn)), CAST(2027 AS SMALLINT), TRY_CAST(factor AS DOUBLE)
  FROM read_csv('{{raw}}/hfin/vbp_factors_fy2027.txt', auto_detect = false, delim = '\t', quote = '', escape = '', header = false,
    skip = 2, null_padding = true, strict_mode = false,
    columns = {'ccn': 'VARCHAR', 'factor': 'VARCHAR', 'c3': 'VARCHAR', 'c4': 'VARCHAR', 'c5': 'VARCHAR', 'c6': 'VARCHAR'})
),
vbp AS (
  SELECT
    coalesce(f.ccn, t.ccn) AS ccn,
    'VBP' AS program,
    coalesce(f.fiscal_year, t.fiscal_year) AS fiscal_year,
    t.score, f.factor, t.clinical, t.person, t.safety, t.efficiency
  FROM (SELECT * FROM factors WHERE regexp_matches(ccn, '^[0-9A-Z]{6}$') AND factor IS NOT NULL) f
  FULL OUTER JOIN tps t ON t.ccn = f.ccn AND t.fiscal_year = f.fiscal_year
)
SELECT
  ccn, program, fiscal_year, score,
  penalized,
  CASE WHEN penalized THEN 0.99 WHEN penalized = false THEN 1.0 END AS adjustment_factor,
  CASE WHEN penalized THEN -1.0 WHEN penalized = false THEN 0.0 END AS adjustment_pct,
  CAST(NULL AS DOUBLE) AS vbp_clinical_outcomes_score,
  CAST(NULL AS DOUBLE) AS vbp_person_community_score,
  CAST(NULL AS DOUBLE) AS vbp_safety_score,
  CAST(NULL AS DOUBLE) AS vbp_efficiency_score
FROM hac
UNION ALL
SELECT
  ccn, program, fiscal_year, round(score, 4),
  factor < 1 AS penalized,
  factor AS adjustment_factor,
  round((factor - 1) * 100, 4) AS adjustment_pct,
  round(clinical, 4), round(person, 4), round(safety, 4), round(efficiency, 4)
FROM vbp
