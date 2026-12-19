-- Work RVUs per clinician: Medicare Part B service volumes (medicare_service, the data year) priced
-- with the work RVU of each HCPCS code in the SAME year's Physician Fee Schedule (hcpcs_rvus, joined
-- on code and year; the guard below stops the build when the years differ). Only codes paid under the
-- fee schedule (status A, R or T) earn work RVUs: a few excluded or non-covered codes carry a work
-- RVU in the file (status X 90480, the COVID-19 vaccine administration, is 8M services) but are not
-- physician fee schedule work.
-- One row per NPI in medicare_service, per year. Medicare fee-for-service only, so this is a floor
-- on the clinician's productivity, not the total.
--
-- The service file carries no modifiers, so a surgical code billed by an assistant at surgery (paid
-- 14 to 16% of the fee) or by an optometrist for post-operative care only (about 20%) looks like the
-- whole operation. Priced at the full work RVU, optometrists come out with 64% of their work RVUs
-- from cataract surgery they did not perform. So for codes with a 10- or 90-day global period, a row
-- whose average allowed amount is under 40% of the national fee is credited in proportion to what
-- Medicare allowed (work RVU x allowed / fee); every other row gets the full work RVU. Allowed
-- amounts cluster either under 25% or above 60% of the fee, so the cut is not sensitive.
-- `unadjusted_wrvus` keeps the figure without this correction.
--
-- Also counts the clinician's ASC-eligible procedures (asc_procedures, separately paid) and how many
-- of them were done in a facility setting. Partial services are left out of those two counts.
WITH guard AS (
  SELECT CASE WHEN EXISTS (
    SELECT DISTINCT year FROM read_parquet('{{parquet}}/medicare_service.parquet')
    EXCEPT
    SELECT DISTINCT year FROM read_parquet('{{parquet}}/hcpcs_rvus.parquet')
  ) THEN error('hcpcs_rvus is missing a fee schedule year present in medicare_service: update RAW.pfs_rvu') END AS ok
),
svc AS (
  SELECT
    s.npi, s.year, s.hcpcs_code, s.place_of_service, s.state, s.specialty, s.tot_srvcs,
    CASE WHEN r.status_code IN ('A', 'R', 'T') THEN coalesce(r.work_rvu, 0) ELSE 0 END AS work_rvu,
    -- A partial service: an assistant at surgery or post-operative care only (see the note above).
    coalesce(r.global_days IN ('010', '090')
      AND least(r.facility_total_rvu, r.nonfacility_total_rvu) * r.conversion_factor > 0
      AND s.avg_allowed < 0.4 * least(r.facility_total_rvu, r.nonfacility_total_rvu) * r.conversion_factor, false) AS partial,
    greatest(s.avg_allowed, 0) / nullif(least(r.facility_total_rvu, r.nonfacility_total_rvu) * r.conversion_factor, 0) AS fee_ratio,
    a.hcpcs_code IS NOT NULL AS asc_eligible
  FROM read_parquet('{{parquet}}/medicare_service.parquet') s
  LEFT JOIN read_parquet('{{parquet}}/hcpcs_rvus.parquet') r ON r.hcpcs_code = s.hcpcs_code AND r.year = s.year
  LEFT JOIN read_parquet('{{parquet}}/asc_procedures.parquet') a ON a.hcpcs_code = s.hcpcs_code AND a.separately_paid
  CROSS JOIN guard
  WHERE guard.ok IS NULL
),
per AS (
  SELECT
    npi, year,
    mode(specialty) AS specialty,
    mode(state) AS state,
    sum(tot_srvcs * work_rvu * CASE WHEN partial THEN fee_ratio ELSE 1 END) AS total_wrvus,
    sum(tot_srvcs * work_rvu) AS unadjusted_wrvus,
    coalesce(sum(tot_srvcs * work_rvu * CASE WHEN partial THEN fee_ratio ELSE 1 END) FILTER (WHERE place_of_service = 'F'), 0) AS facility_wrvus,
    sum(tot_srvcs) AS services,
    coalesce(sum(tot_srvcs) FILTER (WHERE work_rvu > 0), 0) AS wrvu_services,
    CAST(count(DISTINCT hcpcs_code) AS INTEGER) AS codes,
    coalesce(sum(tot_srvcs) FILTER (WHERE asc_eligible AND NOT partial), 0) AS asc_eligible_services,
    coalesce(sum(tot_srvcs) FILTER (WHERE asc_eligible AND NOT partial AND place_of_service = 'F'), 0) AS asc_eligible_facility_services
  FROM svc
  GROUP BY npi, year
),
typed AS (
  SELECT per.*, m.entity_type
  FROM per
  LEFT JOIN read_parquet('{{parquet}}/medicare_provider.parquet') m ON m.npi = per.npi AND m.year = per.year
)
SELECT
  npi, year, entity_type, specialty, state,
  round(total_wrvus, 2) AS total_wrvus,
  round(unadjusted_wrvus, 2) AS unadjusted_wrvus,
  round(facility_wrvus, 2) AS facility_wrvus,
  services, wrvu_services, codes,
  asc_eligible_services, asc_eligible_facility_services,
  -- Where the clinician stands among individuals of the same Medicare specialty with any work RVUs,
  -- nationally: 0 = lowest, 100 = highest. NULL for organizations and for clinicians with none.
  CASE WHEN entity_type = 'I' AND total_wrvus > 0 AND specialty IS NOT NULL
    THEN round(100 * percent_rank() OVER (PARTITION BY (entity_type = 'I' AND total_wrvus > 0 AND specialty IS NOT NULL), specialty, year ORDER BY total_wrvus), 1)
  END AS specialty_percentile
FROM typed
