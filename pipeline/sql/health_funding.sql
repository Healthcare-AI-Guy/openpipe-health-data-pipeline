-- SEC Form D: money raised by private health companies. One row per offering, as its latest filing states it.
--
-- A company files a notice (D) and may correct or update it (D/A). Each amendment names the filing it replaces, so
-- the chain is followed to its first notice and only the newest version is kept. An amendment whose earlier filing is
-- not in the data is attached to the company's notice with the same first sale date, when there is one.
--
-- Form D has a health industry group, but many digital health companies pick "Other Technology" or "Other". So a company
-- is included when, in this order (health_basis):
--   industry       this filing is in a health industry group
--   other_filing   another of the company's filings is
--   name           its name says so (health, medical, therapeutics ...), property and hospitality groups excluded
--   npi_registry   an organization with exactly its name in its city is in the NPI registry
--   reviewed       a short list checked by hand
-- Pooled investment funds, which include vehicles that buy one company's shares, are left out.
--
-- npi is set only when exactly one organization in the NPI registry has the same name in the same state.
WITH RECURSIVE f AS (
  SELECT ACCESSIONNUMBER AS id, SUBMISSIONTYPE = 'D/A' AS amended, FILED::DATE AS filed, PREVIOUSACCESSIONNUMBER AS prev,
    try_cast(CIK AS BIGINT) AS cik, trim(ENTITYNAME) AS company, try_cast(SALE_DATE AS DATE) AS sale_date, STATEORCOUNTRY AS state,
    INDUSTRYGROUPTYPE AS industry,
    INDUSTRYGROUPTYPE IN ('Biotechnology', 'Pharmaceuticals', 'Health Insurance', 'Hospitals and Physicians', 'Other Health Care') AS health,
    trim(regexp_replace(regexp_replace(upper(ENTITYNAME), '[^A-Z0-9 ]', '', 'g'), '\s+(INC|INCORPORATED|CORP|CORPORATION|CO|COMPANY|LLC|LP|LLP|PLLC|PC|LTD)$', '')) AS name_key,
    * EXCLUDE (ACCESSIONNUMBER, SUBMISSIONTYPE, FILED, PREVIOUSACCESSIONNUMBER, CIK, ENTITYNAME, SALE_DATE, STATEORCOUNTRY, INDUSTRYGROUPTYPE)
  FROM read_parquet('{{raw}}/form_d.parquet')
),
notice AS (
  SELECT cik, sale_date, min(id) AS id FROM f WHERE NOT amended AND sale_date IS NOT NULL GROUP BY ALL
),
parent AS (
  SELECT f.id, coalesce(p.id, CASE WHEN f.amended AND notice.id < f.id THEN notice.id END) AS parent
  FROM f LEFT JOIN f p ON p.id = f.prev AND p.cik = f.cik AND p.filed <= f.filed AND p.id <> f.id
    LEFT JOIN notice ON notice.cik = f.cik AND notice.sale_date = f.sale_date
),
chain AS (
  SELECT id, id AS root FROM parent WHERE parent IS NULL
  UNION ALL
  SELECT parent.id, chain.root FROM parent JOIN chain ON parent.parent = chain.id
),
org AS (
  SELECT state, name_key, any_value(npi) AS npi, count(*) AS n, list(upper(city)) AS cities FROM (
    SELECT npi, state, city, trim(regexp_replace(regexp_replace(upper(org_name), '[^A-Z0-9 ]', '', 'g'), '\s+(INC|INCORPORATED|CORP|CORPORATION|CO|COMPANY|LLC|LP|LLP|PLLC|PC|LTD)$', '')) AS name_key
    FROM read_parquet('{{parquet}}/providers.parquet') WHERE entity_type = 'O')
  GROUP BY state, name_key
),
versions AS (
  SELECT f.*, chain.root, org.npi AS org_npi, org.n AS org_n, coalesce(list_contains(org.cities, upper(trim(f.CITY))), false) AS same_city,
    row_number() OVER newest AS version, count(*) OVER (PARTITION BY root) AS filings,
    min(filed) OVER (PARTITION BY root) AS first_filed, max(filed) OVER (PARTITION BY root) AS last_filed
  FROM f JOIN chain USING (id) LEFT JOIN org USING (state, name_key)
  WINDOW newest AS (PARTITION BY root ORDER BY filed DESC, amended DESC, id DESC)
),
picked AS (
  SELECT *, CASE
      WHEN health THEN 'industry'
      WHEN cik IN (SELECT cik FROM f WHERE health) THEN 'other_filing'
      WHEN industry IN ('Other', 'Other Technology', 'Computers', 'Business Services', 'Manufacturing', 'Retailing', 'Insurance', 'Telecommunications')
        AND regexp_matches(company, '(?i)(health|\bmed(ical|icine|icines|tech)\b|\bbiomed|clinic|pharma|\bpatients?\b|therapeutic|surgic|\bsurgery|\bdental\b|biotech|bioscien|diagnostic|genomic|hospitals?\b|oncolog)')
        AND NOT regexp_matches(company, '(?i)(healthy|\bpets?\b|veterinar|animal|a series of|\bseries [a-z0-9]+ (llc|lp)\b)') THEN 'name'
      WHEN industry IN ('Other', 'Other Technology', 'Computers', 'Business Services') AND same_city THEN 'npi_registry'
      -- Olive AI, Commure, Abridge, Tempus, 23andMe, Aetion, Benchling, Calm, Candid, Certify Data Systems, ClearDATA, Curebase, Freenome, Innovaccer,
      -- IntelyCare, Jiff, LeanTaaS, Overjet, Papa, Pearl, Proscia, Syapse, Thriveworks, Unlearn, Verifiable, Viz.ai, Zocdoc
      WHEN cik IN (1639542, 1717731, 1737537, 1717115, 1414053, 1701993, 1687403, 1721834, 1715924, 1283075, 1521828, 1757561, 1676446, 1651343,
        1694706, 1622686, 1491408, 1809302, 1709747, 1777166, 1625007, 1612249, 1875590, 1809917, 1873843, 1686122, 1417902) THEN 'reviewed'
    END AS health_basis
  FROM versions WHERE version = 1
)
SELECT root AS offering_id, cik, company, nullif(PREVIOUSNAMES, '') AS previous_names, nullif(trim(CITY), '') AS city,
  CASE WHEN regexp_full_match(state, '[A-Z]{2}') THEN state END AS state,
  CASE WHEN regexp_matches(ZIPCODE, '^[0-9]{5}(-?[0-9]{4})?$') AND regexp_full_match(state, '[A-Z]{2}') THEN left(ZIPCODE, 5) END AS zip5,
  CASE WHEN org_n = 1 THEN org_npi END::BIGINT AS npi,
  industry, health_basis, nullif(REVENUERANGE, '') AS revenue_range, try_cast(YEAROFINC_VALUE_ENTERED AS SMALLINT) AS year_founded,
  CASE WHEN sale_date <= last_filed + 366 THEN sale_date END AS first_sale_date, first_filed, last_filed, filings::INTEGER AS filings,
  try_cast(TOTALOFFERINGAMOUNT AS DOUBLE) AS amount_offered, coalesce(try_cast(TOTALAMOUNTSOLD AS DOUBLE), 0) AS amount_sold,
  coalesce(try_cast(TOTALAMOUNTSOLD AS DOUBLE), 0) > 1e10 AS amount_suspect,
  coalesce(ISBUSINESSCOMBINATIONTRANS = 'true', false) AS is_merger_or_exchange,
  try_cast(TOTALNUMBERALREADYINVESTED AS INTEGER) AS investors, try_cast(MINIMUMINVESTMENTACCEPTED AS DOUBLE) AS minimum_investment,
  coalesce(ISEQUITYTYPE = 'true', false) AS sells_equity, coalesce(ISDEBTTYPE = 'true', false) AS sells_debt,
  try_cast(SALESCOMM_DOLLARAMOUNT AS DOUBLE) AS sales_commissions, try_cast(FINDERSFEE_DOLLARAMOUNT AS DOUBLE) AS finders_fees,
  id AS latest_filing_id, 'https://www.sec.gov/Archives/edgar/data/' || cik || '/' || replace(id, '-', '') || '/' || id || '-index.htm' AS filing_url
FROM picked WHERE health_basis IS NOT NULL
