-- Care Compare Medical Equipment Suppliers directory: one row per Medicare-enrolled DMEPOS
-- supplier location (products supplied, specialties, competitive bidding status, coordinates).
-- CMS does not publish NPI in this directory, so we link locations to dme_suppliers (and then
-- NPPES organization providers) by deterministic (phone, zip5), (address, zip5), and (name, zip5)
-- matches. `in_dme_suppliers` marks whether the linked NPI billed Medicare DMEPOS in 2024.
WITH loc AS (
  SELECT
    trim(provider_id) AS provider_id,
    acceptsassignement = 'True' AS accepts_assignment,
    is_contracted_for_cba = 'True' AS is_contracted_for_cba,
    TRY_CAST(participationbegindate AS DATE) AS participation_begin_date,
    nullif(upper(trim(businessname)), '') AS business_name,
    nullif(upper(trim(practicename)), '') AS practice_name,
    nullif(upper(trim(practiceaddress1)), '') AS address1,
    nullif(upper(trim(practiceaddress2)), '') AS address2,
    nullif(upper(trim(practicecity)), '') AS city,
    CASE WHEN regexp_full_match(upper(trim(practicestate)), '[A-Z]{2}') THEN upper(trim(practicestate)) END AS state,
    CASE WHEN length(regexp_replace(coalesce(practicezip9code, ''), '\D', '', 'g')) >= 5
         THEN left(regexp_replace(practicezip9code, '\D', '', 'g'), 5) END AS zip5,
    CASE WHEN length(regexp_replace(coalesce(telephonenumber, ''), '\D', '', 'g')) = 10
         THEN regexp_replace(telephonenumber, '\D', '', 'g') END AS phone,
    nullif(trim(specialitieslist), '') AS specialties,
    nullif(trim(providertypelist), '') AS provider_types,
    nullif(trim(supplieslist), '') AS supplies,
    TRY_CAST(latitude AS DOUBLE) AS latitude,
    TRY_CAST(longitude AS DOUBLE) AS longitude,
    regexp_replace(upper(trim(coalesce(practiceaddress1, ''))), '[^A-Z0-9]', '', 'g') AS addr_norm
  FROM read_csv('{{raw}}/dme/supplier_locations.csv', header = true, all_varchar = true)
  WHERE nullif(trim(provider_id), '') IS NOT NULL
),
pr AS (
  SELECT
    npi,
    upper(trim(name)) AS name,
    regexp_replace(upper(trim(coalesce(address1, ''))), '[^A-Z0-9]', '', 'g') AS addr_norm,
    zip5,
    CASE WHEN length(regexp_replace(coalesce(phone, ''), '\D', '', 'g')) = 10
         THEN regexp_replace(phone, '\D', '', 'g') END AS phone
  FROM read_parquet('{{parquet}}/providers.parquet')
  WHERE entity_type = 'O'
),
ds AS (
  SELECT
    d.npi,
    upper(trim(d.last_org_name)) AS ds_name,
    d.zip5,
    d.tot_payment,
    pr.name AS pr_name,
    pr.addr_norm,
    pr.phone
  FROM read_parquet('{{parquet}}/dme_suppliers.parquet') d
  LEFT JOIN pr USING (npi)
),
-- Tier 1: match to a 2024 Medicare DMEPOS billing supplier on (phone, zip5), preferring address/name agreement.
m_ds_phone AS (
  SELECT
    loc.provider_id,
    arg_max(
      ds.npi,
      (CASE WHEN left(ds.addr_norm, 6) = left(loc.addr_norm, 6) THEN 4 ELSE 0 END
       + CASE WHEN left(ds.ds_name, 5) IN (left(loc.business_name, 5), left(loc.practice_name, 5)) THEN 2 ELSE 0 END) * 1e12
      + coalesce(ds.tot_payment, 0)
    ) AS npi
  FROM loc
  JOIN ds ON ds.phone = loc.phone AND ds.zip5 = loc.zip5 AND loc.phone IS NOT NULL
  WHERE left(ds.addr_norm, 6) = left(loc.addr_norm, 6)
     OR left(ds.ds_name, 5) IN (left(loc.business_name, 5), left(loc.practice_name, 5))
  GROUP BY 1
),
-- Tier 2: match to a 2024 DMEPOS supplier on exact normalized (address1, zip5) with name prefix or unique candidate.
m_ds_addr AS (
  SELECT
    loc.provider_id,
    arg_max(ds.npi, coalesce(ds.tot_payment, 0)) AS npi
  FROM loc
  JOIN ds ON ds.addr_norm = loc.addr_norm AND ds.zip5 = loc.zip5 AND length(loc.addr_norm) >= 6
  WHERE left(ds.ds_name, 5) IN (left(loc.business_name, 5), left(loc.practice_name, 5))
     OR left(ds.pr_name, 5) IN (left(loc.business_name, 5), left(loc.practice_name, 5))
  GROUP BY 1
),
-- Tier 3: exact normalized business/practice name + zip5 in dme_suppliers, only when unambiguous.
-- A chain (WALGREEN CO, CVS) has one NPI per store and often several stores in a ZIP, so a name match
-- alone would pin every store to one of them. Keep it only when the location has one candidate NPI,
-- that NPI is not already linked to another location by phone or address, and no other location
-- claims it by name.
m_ds_name_any AS (
  SELECT loc.provider_id, min(ds.npi) AS npi
  FROM loc
  JOIN ds ON ds.zip5 = loc.zip5
    AND (ds.ds_name IN (loc.business_name, loc.practice_name) OR ds.pr_name IN (loc.business_name, loc.practice_name))
  GROUP BY 1
  HAVING count(DISTINCT ds.npi) = 1
),
m_ds_name AS (
  SELECT provider_id, npi
  FROM m_ds_name_any
  WHERE provider_id NOT IN (SELECT provider_id FROM m_ds_phone UNION ALL SELECT provider_id FROM m_ds_addr)
    AND npi NOT IN (SELECT npi FROM m_ds_phone UNION ALL SELECT npi FROM m_ds_addr)
  QUALIFY count(*) OVER (PARTITION BY npi) = 1
),
-- Tier 4: fallback to NPPES organization providers (newly enrolled or zero-2024-FFS suppliers) when unique and confirmed.
m_pr_phone AS (
  SELECT loc.provider_id, min(pr.npi) AS npi
  FROM loc
  JOIN pr ON pr.phone = loc.phone AND pr.zip5 = loc.zip5 AND loc.phone IS NOT NULL
  WHERE left(pr.addr_norm, 6) = left(loc.addr_norm, 6)
     OR left(pr.name, 5) IN (left(loc.business_name, 5), left(loc.practice_name, 5))
  GROUP BY 1
  HAVING count(DISTINCT pr.npi) = 1
),
m_pr_addr AS (
  SELECT loc.provider_id, min(pr.npi) AS npi
  FROM loc
  JOIN pr ON pr.addr_norm = loc.addr_norm AND pr.zip5 = loc.zip5 AND length(loc.addr_norm) >= 6
    AND (pr.name IN (loc.business_name, loc.practice_name) OR left(pr.name, 6) IN (left(loc.business_name, 6), left(loc.practice_name, 6)))
  GROUP BY 1
  HAVING count(DISTINCT pr.npi) = 1
),
matched AS (
  SELECT
    loc.*,
    coalesce(p.npi, a.npi, n.npi, pp.npi, pa.npi) AS npi,
    -- Whether the linked NPI billed Medicare DMEPOS in 2024, whichever tier linked it.
    coalesce(coalesce(p.npi, a.npi, n.npi, pp.npi, pa.npi) IN (SELECT npi FROM ds), false) AS in_dme_suppliers
  FROM loc
  LEFT JOIN m_ds_phone p USING (provider_id)
  LEFT JOIN m_ds_addr a USING (provider_id)
  LEFT JOIN m_ds_name n USING (provider_id)
  LEFT JOIN m_pr_phone pp USING (provider_id)
  LEFT JOIN m_pr_addr pa USING (provider_id)
)
SELECT
  provider_id,
  npi,
  in_dme_suppliers,
  business_name,
  practice_name,
  accepts_assignment,
  is_contracted_for_cba,
  participation_begin_date,
  address1,
  address2,
  city,
  state,
  zip5,
  phone,
  specialties,
  provider_types,
  supplies,
  latitude,
  longitude
FROM matched
