-- Site-of-service rollup: for each HCPCS code and state, how many Medicare Part B services were
-- delivered in a facility (hospital, surgery center) and how many in an office, with a flag for
-- procedures Medicare covers in an ambulatory surgery center. Built from the medicare_service,
-- hcpcs_rvus and asc_procedures Parquet. facility_share + office_share = 1.
--
-- Two kinds of row would count one operation twice and are left out, so `services` here is lower
-- than rollup_hcpcs_state.services for surgical codes:
--   1. the surgery center's own facility claim (specialty 'Ambulatory Surgical Center'), which
--      repeats the surgeon's claim for the same operation;
--   2. partial services on codes with a 10- or 90-day global period (an assistant at surgery, or
--      post-operative care only), recognised as in provider_wrvus.sql: average allowed amount under
--      40% of the national fee. Without this, cataract surgery reads as 54% "office", because
--      optometrists bill the surgical code from their offices for follow-up care.
WITH guard AS (
  SELECT CASE WHEN EXISTS (
    SELECT DISTINCT year FROM read_parquet('{{parquet}}/medicare_service.parquet')
    EXCEPT
    SELECT DISTINCT year FROM read_parquet('{{parquet}}/hcpcs_rvus.parquet')
  ) THEN error('hcpcs_rvus is missing a fee schedule year present in medicare_service: update RAW.pfs_rvu') END AS ok
),
svc AS (
  SELECT s.hcpcs_code, s.state, s.year, s.npi, s.place_of_service, s.tot_srvcs
  FROM read_parquet('{{parquet}}/medicare_service.parquet') s
  LEFT JOIN read_parquet('{{parquet}}/hcpcs_rvus.parquet') r ON r.hcpcs_code = s.hcpcs_code AND r.year = s.year
  CROSS JOIN guard
  WHERE guard.ok IS NULL
    AND s.state IS NOT NULL
    AND s.specialty IS DISTINCT FROM 'Ambulatory Surgical Center'
    AND NOT coalesce(r.global_days IN ('010', '090')
      AND least(r.facility_total_rvu, r.nonfacility_total_rvu) * r.conversion_factor > 0
      AND s.avg_allowed < 0.4 * least(r.facility_total_rvu, r.nonfacility_total_rvu) * r.conversion_factor, false)
),
vol AS (
  SELECT
    hcpcs_code, state, year,
    coalesce(sum(tot_srvcs) FILTER (WHERE place_of_service = 'F'), 0) AS facility_services,
    coalesce(sum(tot_srvcs) FILTER (WHERE place_of_service = 'O'), 0) AS office_services,
    CAST(count(DISTINCT npi) AS INTEGER) AS providers,
    CAST(count(DISTINCT npi) FILTER (WHERE place_of_service = 'F') AS INTEGER) AS facility_providers,
    CAST(count(DISTINCT npi) FILTER (WHERE place_of_service = 'O') AS INTEGER) AS office_providers
  FROM svc
  GROUP BY 1, 2, 3
  HAVING sum(tot_srvcs) > 0
)
SELECT
  v.hcpcs_code, v.state, v.year,
  a.hcpcs_code IS NOT NULL AND a.separately_paid AS asc_eligible,
  coalesce(a.office_based, false) AS asc_office_based,
  v.providers, v.facility_providers, v.office_providers,
  v.facility_services, v.office_services,
  v.facility_services + v.office_services AS services,
  round(v.facility_services / (v.facility_services + v.office_services), 4) AS facility_share,
  round(1 - round(v.facility_services / (v.facility_services + v.office_services), 4), 4) AS office_share
FROM vol v
LEFT JOIN read_parquet('{{parquet}}/asc_procedures.parquet') a ON a.hcpcs_code = v.hcpcs_code
