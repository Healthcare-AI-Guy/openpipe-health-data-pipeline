-- The EHR a hospital runs, one row per hospital, from its latest decodable Promoting Interoperability
-- attestation (hospital_ehr_products). A hospital attests to a bundle of certified products from
-- several developers; the primary one is chosen as:
--   1. the developer of a core inpatient EHR product (is_core_ehr). About 1% of attestations carry
--      core products from two developers (a migration under way, or a merged system); the one with
--      more products is picked and the row is flagged basis = 'multiple_core_products';
--   2. otherwise the developer with the most attested products (basis = 'most_products').
-- Ties break toward the developer more hospitals attest to nationally, then by name, so reloads agree.
WITH p AS (SELECT * FROM read_parquet('{{parquet}}/hospital_ehr_products.parquet')),
national AS (SELECT developer, count(DISTINCT ccn) AS hospitals FROM p GROUP BY 1),
dev AS (
  SELECT p.ccn, p.year, p.developer, any_value(p.vendor) AS vendor,
    bool_or(p.is_core_ehr) AS has_core,
    count(*) AS products,
    max(p.product) FILTER (WHERE p.is_core_ehr) AS core_product,
    any_value(p.cehrt_id) AS cehrt_id
  FROM p GROUP BY 1, 2, 3
),
ranked AS (
  SELECT dev.*,
    row_number() OVER (PARTITION BY dev.ccn, dev.year
      ORDER BY dev.has_core DESC, dev.products DESC, national.hospitals DESC, dev.developer) AS rnk,
    count(*) OVER (PARTITION BY dev.ccn, dev.year) AS developer_count,
    count(*) FILTER (WHERE dev.has_core) OVER (PARTITION BY dev.ccn, dev.year) AS core_developers,
    sum(dev.products) OVER (PARTITION BY dev.ccn, dev.year) AS product_count
  FROM dev JOIN national USING (developer)
),
prim AS (
  SELECT *, CASE WHEN core_developers = 1 THEN 'core_product' WHEN core_developers > 1 THEN 'multiple_core_products' ELSE 'most_products' END AS basis
  FROM ranked WHERE rnk = 1
),
others AS (
  -- Other vendors on the same attestation, biggest bundle first. A vendor can appear under two
  -- developer names (MEDHOST and MEDHOST Cloud Services), so it is listed once and never as its own "other".
  SELECT ccn, year, string_agg(vendor, '; ' ORDER BY products DESC, vendor) AS other_vendors
  FROM (
    SELECT r.ccn, r.year, r.vendor, sum(r.products) AS products
    FROM ranked r JOIN prim ON prim.ccn = r.ccn AND prim.year = r.year
    WHERE r.rnk > 1 AND r.vendor <> prim.vendor
    GROUP BY 1, 2, 3
  )
  GROUP BY 1, 2
),
-- A switch is claimed between two years that each name exactly one core EHR developer. Years between them that name both
-- (the changeover) or have no attestation do not hide it. It is dated by the first year the new vendor was attested.
settled AS (
  SELECT ccn, year, vendor, lag(vendor) OVER w AS from_vendor, lag(year) OVER w AS from_year
  FROM prim WHERE basis = 'core_product' WINDOW w AS (PARTITION BY ccn ORDER BY year)
),
switch AS (
  SELECT s.ccn, s.from_vendor, min(p.year) AS change_year
  FROM (SELECT * FROM settled WHERE from_vendor <> vendor QUALIFY row_number() OVER (PARTITION BY ccn ORDER BY year DESC) = 1) s
  JOIN p ON p.ccn = s.ccn AND p.vendor = s.vendor AND p.is_core_ehr AND p.year > s.from_year AND p.year <= s.year
  GROUP BY 1, 2
),
latest AS (SELECT * FROM prim QUALIFY row_number() OVER (PARTITION BY ccn ORDER BY year DESC) = 1)
SELECT
  l.ccn,
  l.year,
  l.vendor,
  l.developer,
  -- With no core product on the attestation there is no single product to name.
  l.core_product AS product,
  l.basis,
  CAST(l.developer_count AS SMALLINT) AS developer_count,
  CAST(l.product_count AS SMALLINT) AS product_count,
  o.other_vendors,
  coalesce(w.from_vendor, prev.vendor) AS previous_vendor,
  -- NULL when the latest year is ambiguous or there is no earlier year to compare with.
  CASE WHEN w.ccn IS NOT NULL THEN true WHEN l.basis = 'core_product' AND t.from_vendor IS NOT NULL THEN false END AS vendor_changed,
  w.change_year,
  l.cehrt_id,
  'CMS Promoting Interoperability attestation, program year ' || l.year || ', decoded against the ONC CHPL' AS source
FROM latest l
LEFT JOIN others o ON o.ccn = l.ccn AND o.year = l.year
LEFT JOIN switch w ON w.ccn = l.ccn
LEFT JOIN settled t ON t.ccn = l.ccn AND t.year = l.year
LEFT JOIN prim prev ON prev.ccn = l.ccn AND prev.year = l.year - 1
