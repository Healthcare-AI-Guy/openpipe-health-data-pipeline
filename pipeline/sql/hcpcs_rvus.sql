-- Medicare Physician Fee Schedule Relative Value File (PPRRVU): relative value units per HCPCS code,
-- for the fee schedule year of the medicare_service volumes (see RAW.pfs_rvu in pipeline/sources.ts).
-- One row per code: the global row (no modifier). A code that only exists with a modifier keeps its
-- professional-component (26) row. The file's CPT short descriptions are not carried (AMA copyright);
-- join to hcpcs for the CMS description.
-- The file has title lines before the data, so columns are read by position:
--   0 HCPCS, 1 MOD, 3 STATUS CODE, 5 WORK RVU, 6 NON-FAC PE RVU, 8 FACILITY PE RVU, 10 MP RVU,
--   11 NON-FACILITY TOTAL, 12 FACILITY TOTAL, 14 GLOB DAYS, then CONV FACTOR, which is column 24 up
--   to 2025 and column 25 from 2026 (a PRIC IND column was added before it). The header row says which.
WITH rows_ AS (
  SELECT *
  FROM read_csv('{{raw}}/pfs_rvu/pprrvu24_oct.csv', header = false, all_varchar = true, delim = ',', quote = '"', escape = '"', null_padding = true)
),
hdr AS (
  SELECT CASE
    WHEN bool_or(trim(column24) = 'FACTOR') THEN 24
    WHEN bool_or(trim(column25) = 'FACTOR') THEN 25
    ELSE error('PPRRVU header row not found or CONV FACTOR not at column 24/25')
  END AS cf_col
  FROM rows_
  WHERE trim(column00) = 'HCPCS'
),
src AS (
  SELECT rows_.*, CASE WHEN hdr.cf_col = 24 THEN column24 ELSE column25 END AS conv_factor
  FROM rows_, hdr
  WHERE regexp_matches(column00, '^[0-9A-Z]{5}$')
    AND column00 != 'HCPCS'
)
SELECT
  column00 AS hcpcs_code,
  CAST({{year}} AS SMALLINT) AS year,
  nullif(trim(column01), '') AS modifier,
  nullif(trim(column03), '') AS status_code,
  TRY_CAST(column05 AS DOUBLE) AS work_rvu,
  TRY_CAST(column06 AS DOUBLE) AS nonfacility_pe_rvu,
  TRY_CAST(column08 AS DOUBLE) AS facility_pe_rvu,
  TRY_CAST(column10 AS DOUBLE) AS malpractice_rvu,
  TRY_CAST(column11 AS DOUBLE) AS nonfacility_total_rvu,
  TRY_CAST(column12 AS DOUBLE) AS facility_total_rvu,
  nullif(trim(column14), '') AS global_days,
  TRY_CAST(conv_factor AS DOUBLE) AS conversion_factor
FROM src
QUALIFY row_number() OVER (PARTITION BY column00 ORDER BY (nullif(trim(column01), '') IS NOT NULL), column01) = 1
