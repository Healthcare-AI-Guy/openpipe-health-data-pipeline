-- Signals: one row per dated event about one clinician, organization, hospital or nursing home, so "what changed, and
-- for whom" is one table. Built from the five signal source tables plus four existing entity-keyed event tables; every
-- row names the table it came from (source_table).
--
--   pending_enrollment          a clinician on CMS's weekly list of pending initial Medicare enrollment applications
--   ownership_change            a hospital or nursing home changed owner, or was merged into its buyer
--   price_transparency_action   CMS took an enforcement action on a hospital under the price transparency rule
--   readmission_penalty         a hospital whose Medicare payments are reduced for excess readmissions this fiscal year
--   mips_penalty                a clinician with a negative MIPS payment adjustment
--   nursing_home_penalty        a nursing home civil money penalty fine or Medicare payment denial
--   oig_exclusion               a clinician or organization with an NPI on the HHS OIG exclusion list (LEIE)
--   medicare_revocation         a clinician or organization with an NPI whose Medicare enrollment was revoked
--   medicare_optout             a clinician who opted out of Medicare by affidavit
--
-- event_date is never NULL. What it means depends on the signal type:
--   ownership_change, price_transparency_action, nursing_home_penalty, oig_exclusion, medicare_revocation:
--     the date the source prints on the row (effective date, action date, penalty date, exclusion date, revocation date).
--   medicare_optout: the opt-out effective date (the clinician's first opt-out; the file renews it every two years).
--     When that date is still in the future (an affidavit filed for next quarter), event_date is the row's
--     last_updated date, the day CMS recorded it, and detail says when it takes effect: a feed of what happened
--     must not hold events dated after the file was published.
--   pending_enrollment: the list prints no date per row, so event_date is the day CMS released the weekly list that
--     names the clinician (= as_of). It is not the day they applied.
--   readmission_penalty: the first day of the federal fiscal year the payment reduction applies to (FY 2026 =
--     2025-10-01). Neither HRRP file dates the penalty itself.
--   mips_penalty: the first day of the payment year the negative adjustment applies to (performance year + 2,
--     January 1). The QPP file prints no date per row.
-- as_of is always the day the publisher released (or last updated) the file the row came from.
--
-- entity_type for an NPI (OIG exclusions, Medicare revocations) follows the NPI registry when the NPI is in it:
-- type 1 NPIs are clinicians and type 2 are organizations, whatever the source's own name columns suggest (a sole
-- proprietor revoked under an organization name still has a personal NPI). An NPI not in the registry keeps the
-- source's own typing.
--
-- amount is dollars, and only two signal types carry one:
--   - nursing_home_penalty (fines only): the exact CMS fine amount in USD (NULL for payment denials).
--   - mips_penalty (individual participation only): qpp_experience.dollars_at_risk, which is that clinician's own
--     allowed charges times the adjustment. For group and APM participation the published charges are the whole
--     practice's, repeated on every clinician, so amount is NULL rather than a figure counted once per clinician.
--
-- id is built from the source's own keys, so it is the same after a reload as long as the event is still published.
WITH prov AS (
  SELECT npi, entity_type, name, city, state, specialty FROM read_parquet('{{parquet}}/providers.parquet')
),
hosp AS (
  SELECT ccn, name, city, state FROM read_parquet('{{parquet}}/hospitals.parquet')
),
fac AS (
  SELECT facility_id, name, city, state FROM read_parquet('{{parquet}}/facilities.parquet')
),
-- ---------- pending enrollments: one per NPI (a clinician on both lists is taken from the physician list) ----------
pending AS (
  SELECT * FROM read_parquet('{{parquet}}/pending_enrollments.parquet')
  QUALIFY row_number() OVER (PARTITION BY npi ORDER BY provider_class DESC) = 1
),
s_pending AS (
  SELECT
    'pending_enrollment:' || npi AS id,
    'pending_enrollment' AS signal_type,
    'clinician' AS entity_type,
    CAST(npi AS VARCHAR) AS entity_id,
    nullif(trim(concat_ws(' ', first_name, last_name)), '') AS entity_name,
    state,
    city,
    as_of AS event_date,
    as_of,
    CAST(NULL AS DOUBLE) AS amount,
    'Pending initial Medicare enrollment application as a ' || CASE provider_class WHEN 'physician' THEN 'physician' ELSE 'non-physician practitioner' END
      || CASE WHEN specialty IS NOT NULL THEN ' (' || specialty || ')' ELSE '' END
      || CASE WHEN NOT in_registry THEN '; NPI not yet in the registry file' ELSE '' END AS detail,
    'pending_enrollments' AS source_table
  FROM pending
),
-- ---------- ownership changes ----------
s_ownership AS (
  SELECT
    'ownership_change:' || facility_kind || ':' || buyer_enrollment_id || ':' || coalesce(seller_enrollment_id, '') || ':' || coalesce(strftime(effective_date, '%Y%m%d'), '') AS id,
    'ownership_change' AS signal_type,
    facility_kind AS entity_type,
    coalesce(ccn, facility_id) AS entity_id,
    facility_name AS entity_name,
    state,
    city,
    coalesce(effective_date, as_of) AS event_date,
    as_of,
    CAST(NULL AS DOUBLE) AS amount,
    CASE chow_type
      -- The row is the buyer's facility (entity_id is the buyer's CCN): it absorbed the seller's provider number.
      WHEN 'acquisition_merger' THEN 'Acquired ' || coalesce(seller_name, 'an unnamed seller')
        || CASE WHEN seller_ccn IS DISTINCT FROM coalesce(ccn, facility_id) AND seller_ccn IS NOT NULL THEN ' (CCN ' || seller_ccn || ')' ELSE '' END
        || ' and merged it into this provider number; buyer ' || coalesce(buyer_name, 'unnamed') || ' (acquisition/merger)'
      ELSE 'Bought by ' || coalesce(buyer_name, 'an unnamed buyer') || ' from ' || coalesce(seller_name, 'an unnamed seller') || ' (change of ownership)'
    END AS detail,
    'ownership_changes' AS source_table
  FROM read_parquet('{{parquet}}/ownership_changes.parquet')
),
-- ---------- price transparency enforcement ----------
s_price AS (
  SELECT
    'price_transparency_action:' || case_id || ':' || lower(replace(action, ' ', '_')) || ':' || coalesce(strftime(action_date, '%Y%m%d'), '') AS id,
    'price_transparency_action' AS signal_type,
    'hospital' AS entity_type,
    ccn AS entity_id,
    hospital_name AS entity_name,
    state,
    city,
    coalesce(action_date, as_of) AS event_date,
    as_of,
    CAST(NULL AS DOUBLE) AS amount,
    'CMS hospital price transparency enforcement: ' || action || ' (case ' || case_id || ')' AS detail,
    'price_transparency_actions' AS source_table
  FROM read_parquet('{{parquet}}/price_transparency_actions.parquet')
),
-- ---------- readmission penalties: one per hospital with a payment reduction above zero ----------
readm AS (
  SELECT ccn, any_value(fiscal_year) AS fiscal_year, any_value(facility_name) AS facility_name, any_value(state) AS state,
    any_value(payment_reduction_pct) AS payment_reduction_pct, any_value(as_of) AS as_of,
    string_agg(CASE WHEN penalized THEN measure END, ', ' ORDER BY measure) AS measures
  FROM read_parquet('{{parquet}}/hospital_readmissions.parquet')
  GROUP BY ccn
  HAVING any_value(payment_reduction_pct) > 0
),
s_readm AS (
  SELECT
    'readmission_penalty:' || r.ccn || ':fy' || r.fiscal_year AS id,
    'readmission_penalty' AS signal_type,
    'hospital' AS entity_type,
    r.ccn AS entity_id,
    coalesce(h.name, r.facility_name) AS entity_name,
    coalesce(h.state, r.state) AS state,
    h.city,
    make_date(r.fiscal_year - 1, 10, 1) AS event_date,
    r.as_of,
    CAST(NULL AS DOUBLE) AS amount,
    'Medicare readmissions penalty for fiscal year ' || r.fiscal_year || ' (from ' || strftime(make_date(r.fiscal_year - 1, 10, 1), '%Y-%m-%d') || '): payments reduced ' || trim(printf('%.2f', r.payment_reduction_pct)) || '%'
      || CASE WHEN r.measures IS NOT NULL THEN ' (excess readmissions in: ' || r.measures || ')' ELSE '' END AS detail,
    'hospital_readmissions' AS source_table
  FROM readm r
  LEFT JOIN hosp h ON h.ccn = r.ccn
),
-- ---------- MIPS penalties: one per clinician and practice with a negative adjustment ----------
s_mips AS (
  SELECT
    'mips_penalty:' || q.provider_key || ':py' || q.performance_year AS id,
    'mips_penalty' AS signal_type,
    'clinician' AS entity_type,
    CAST(q.npi AS VARCHAR) AS entity_id,
    p.name AS entity_name,
    q.practice_state AS state,
    -- the registry city is only the practice's city when the registry puts the clinician in the same state
    CASE WHEN p.state = q.practice_state THEN p.city END AS city,
    make_date(q.performance_year + 2, 1, 1) AS event_date,
    q.as_of,
    CASE WHEN q.charges_scope = 'clinician' THEN q.dollars_at_risk END AS amount,
    'MIPS payment adjustment of ' || trim(printf('%.2f', q.payment_adjustment_pct)) || '% on ' || (q.performance_year + 2) || ' Medicare Part B payments (performance year '
      || q.performance_year || ', final score ' || trim(printf('%.2f', q.final_score)) || ', ' || lower(coalesce(q.participation_option, 'unknown')) || ' participation'
      || CASE WHEN q.non_reporting THEN ', did not report' ELSE '' END || ')' AS detail,
    'qpp_experience' AS source_table
  FROM read_parquet('{{parquet}}/qpp_experience.parquet') q
  LEFT JOIN prov p ON p.npi = q.npi
  WHERE q.payment_adjustment_pct < 0
),
-- ---------- nursing home penalties: fines and Medicare payment denials ----------
s_nh_penalty AS (
  SELECT
    CASE
      WHEN p.penalty_type = 'fine' AND p.fine_id IS NOT NULL
        THEN 'nursing_home_penalty:' || p.facility_id || ':fine:' || p.fine_id
      ELSE 'nursing_home_penalty:' || p.facility_id || ':denial:' || strftime(p.penalty_date, '%Y%m%d')
        || ':' || coalesce(strftime(p.payment_denial_start_date, '%Y%m%d'), '')
        || ':' || coalesce(CAST(p.payment_denial_days AS VARCHAR), '')
    END AS id,
    'nursing_home_penalty' AS signal_type,
    'nursing_home' AS entity_type,
    p.facility_id AS entity_id,
    f.name AS entity_name,
    coalesce(f.state, p.state) AS state,
    f.city,
    coalesce(p.penalty_date, DATE '2026-11-01') AS event_date,
    DATE '2026-11-01' AS as_of,
    p.fine_amount AS amount,
    CASE p.penalty_type
      WHEN 'fine' THEN 'CMS nursing home civil money penalty fine of $' || printf('%,.0f', p.fine_amount)
      ELSE 'CMS nursing home Medicare payment denial'
        || CASE WHEN p.payment_denial_days IS NOT NULL THEN ' for ' || p.payment_denial_days || ' days' ELSE '' END
        || CASE WHEN p.payment_denial_start_date IS NOT NULL THEN ' (starting ' || strftime(p.payment_denial_start_date, '%Y-%m-%d') || ')' ELSE '' END
    END AS detail,
    'nursing_home_penalties' AS source_table
  FROM read_parquet('{{parquet}}/nursing_home_penalties.parquet') p
  LEFT JOIN fac f ON f.facility_id = p.facility_id
),
-- ---------- OIG exclusions (only rows carrying a valid NPI; two OIG duplicate rows collapsed) ----------
excl AS (
  SELECT * FROM read_parquet('{{parquet}}/exclusions.parquet')
  WHERE npi IS NOT NULL
  QUALIFY row_number() OVER (PARTITION BY npi, exclusion_date, exclusion_type ORDER BY entity_type, length(name) DESC, id) = 1
),
s_exclusion AS (
  SELECT
    'oig_exclusion:' || e.npi || ':' || coalesce(strftime(e.exclusion_date, '%Y%m%d'), '') || ':' || lower(replace(coalesce(e.exclusion_type, ''), ' ', '_')) AS id,
    'oig_exclusion' AS signal_type,
    CASE p.entity_type WHEN 'I' THEN 'clinician' WHEN 'O' THEN 'organization'
      ELSE CASE WHEN e.entity_type = 'organization' THEN 'organization' ELSE 'clinician' END END AS entity_type,
    CAST(e.npi AS VARCHAR) AS entity_id,
    coalesce(e.name, p.name) AS entity_name,
    coalesce(e.state, p.state) AS state,
    coalesce(e.city, CASE WHEN p.state = e.state THEN p.city END) AS city,
    coalesce(e.exclusion_date, DATE '2026-12-06') AS event_date,
    DATE '2026-12-06' AS as_of,
    CAST(NULL AS DOUBLE) AS amount,
    'HHS OIG ' || CASE WHEN e.mandatory THEN 'mandatory' ELSE 'permissive' END || ' federal program exclusion (' || e.exclusion_type
      || CASE WHEN e.exclusion_basis IS NOT NULL THEN ': ' || e.exclusion_basis ELSE '' END || ')' AS detail,
    'exclusions' AS source_table
  FROM excl e
  LEFT JOIN prov p ON p.npi = e.npi
),
-- ---------- Medicare revocations (only rows carrying a valid NPI) ----------
s_revocation AS (
  SELECT
    'medicare_revocation:' || r.enrollment_id AS id,
    'medicare_revocation' AS signal_type,
    CASE p.entity_type WHEN 'I' THEN 'clinician' WHEN 'O' THEN 'organization'
      ELSE CASE WHEN r.entity_type = 'organization' THEN 'organization' ELSE 'clinician' END END AS entity_type,
    CAST(r.npi AS VARCHAR) AS entity_id,
    coalesce(r.name, p.name) AS entity_name,
    coalesce(r.state, p.state) AS state,
    CASE WHEN p.state = r.state THEN p.city END AS city,
    coalesce(r.revocation_date, DATE '2026-10-21') AS event_date,
    DATE '2026-10-21' AS as_of,
    CAST(NULL AS DOUBLE) AS amount,
    'Medicare enrollment revoked'
      || CASE WHEN r.revocation_reasons IS NOT NULL THEN ': ' || r.revocation_reasons ELSE '' END
      || CASE WHEN r.reenrollment_bar_end_date IS NOT NULL THEN ' (re-enrollment bar through ' || strftime(r.reenrollment_bar_end_date, '%Y-%m-%d') || ')' ELSE '' END AS detail,
    'medicare_revocations' AS source_table
  FROM read_parquet('{{parquet}}/medicare_revocations.parquet') r
  LEFT JOIN prov p ON p.npi = r.npi
  WHERE r.npi IS NOT NULL
),
-- ---------- Medicare opt-outs ----------
s_optout AS (
  SELECT
    'medicare_optout:' || o.npi AS id,
    'medicare_optout' AS signal_type,
    'clinician' AS entity_type,
    CAST(o.npi AS VARCHAR) AS entity_id,
    coalesce(nullif(trim(concat_ws(' ', o.first_name, o.last_name)), ''), p.name) AS entity_name,
    coalesce(o.state, p.state) AS state,
    coalesce(o.city, CASE WHEN p.state = o.state THEN p.city END) AS city,
    CASE WHEN o.optout_effective_date > DATE '2026-11-16'
      THEN coalesce(o.last_updated, DATE '2026-11-16')
      ELSE coalesce(o.optout_effective_date, o.last_updated, DATE '2026-11-16') END AS event_date,
    DATE '2026-11-16' AS as_of,
    CAST(NULL AS DOUBLE) AS amount,
    CASE WHEN o.optout_effective_date > DATE '2026-11-16'
      THEN 'Filed a Medicare opt-out affidavit taking effect ' || strftime(o.optout_effective_date, '%Y-%m-%d')
      ELSE 'Opted out of Medicare by affidavit' END
      || CASE WHEN o.specialty IS NOT NULL THEN ' (' || o.specialty || ')' ELSE '' END
      || CASE WHEN o.optout_end_date IS NOT NULL THEN '; current period through ' || strftime(o.optout_end_date, '%Y-%m-%d') ELSE '' END AS detail,
    'optouts' AS source_table
  FROM read_parquet('{{parquet}}/optouts.parquet') o
  LEFT JOIN prov p ON p.npi = o.npi
)
SELECT * FROM s_pending
UNION ALL SELECT * FROM s_ownership
UNION ALL SELECT * FROM s_price
UNION ALL SELECT * FROM s_readm
UNION ALL SELECT * FROM s_mips
UNION ALL SELECT * FROM s_nh_penalty
UNION ALL SELECT * FROM s_exclusion
UNION ALL SELECT * FROM s_revocation
UNION ALL SELECT * FROM s_optout
