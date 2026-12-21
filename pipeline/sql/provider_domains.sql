-- Web domains per NPI, from the electronic endpoints in NPPES (Direct addresses and URLs). Built from
-- the provider_endpoints and providers Parquet. One row per NPI and registrable domain; only endpoints
-- with format_matches are used.
--   registrable_domain = the last two labels of the host, lower-cased, without a trailing dot. This is
--                        a deliberate simplification, not the public suffix list: a host under a
--                        two-part suffix such as example.co.uk reduces to co.uk.
--   shared_domain      = 50 or more NPIs use the domain. It does not mean vendor: a large health system
--                        (kp.org) trips it as a vendor does. It is a caution against mapping the
--                        domain back to a single organisation, not a verdict on whose domain it is.
--   is_known_vendor    = the domain is on the hand-kept list below of EHR, HIE, secure-messaging,
--                        clearinghouse and health-data vendors. The list favors precision; an unlisted
--                        domain is not thereby the provider's own.
-- To find a known organisation's own domain, look up its rows by npi: those with is_known_vendor false
-- are candidates, and shared_domain only warns that a candidate is widely shared.
WITH hosts AS (
  -- A URL can carry an e-mail address in its path, so test for a scheme before looking for '@'.
  -- Without a scheme: the part after the last '@' of an address, else a bare host up to any path or port.
  SELECT npi, endpoint_type,
    rtrim(lower(CASE WHEN endpoint LIKE '%://%'
      THEN regexp_extract(endpoint, '://(?:[^/?#]*@)?([^/?#:]*)', 1)
      WHEN endpoint LIKE '%@%' THEN regexp_extract(endpoint, '[^@]*$')
      ELSE regexp_extract(endpoint, '^[^/?#:]*') END), '.') AS host
  FROM read_parquet('{{parquet}}/provider_endpoints.parquet')
  WHERE format_matches
),
domains AS (
  SELECT npi, endpoint_type, array_to_string(str_split(host, '.')[-2:], '.') AS registrable_domain
  FROM hosts
),
per_npi AS (
  SELECT npi, registrable_domain,
    array_to_string(list(DISTINCT endpoint_type ORDER BY endpoint_type), ',') AS endpoint_types
  FROM domains
  -- Two labels of host-name characters and at least one letter: drops bare host names, localhost,
  -- IP addresses and typos such as a comma for a dot.
  WHERE regexp_full_match(registrable_domain, '[\p{L}\p{N}_-]+[.][\p{L}\p{N}_-]+')
    AND regexp_matches(registrable_domain, '\p{L}')
  GROUP BY 1, 2
),
counted AS (
  SELECT *, CAST(count(*) OVER (PARTITION BY registrable_domain) AS INTEGER) AS npi_count
  FROM per_npi
),
-- Precision first: refresh each NPPES release, as a new HISP or EHR Direct domain is otherwise not flagged.
vendors(domain) AS (
  VALUES
    ('abilitynetwork.com'), ('allscriptsdirect.net'), ('athenahealth.com'), ('carecloud.com'),
    ('cerner.com'), ('cernerdirect.com'), ('cernerhs.com'), ('cobius.com'), ('datavant.com'),
    ('direct-ci.com'), ('directaddress.net'), ('directnppes.com'), ('drchrono.com'),
    ('drchronodirect.com'), ('eclinicaldirectplus.com'), ('eclinicalweb.com'), ('epichosted.com'),
    ('inpriva.com'), ('iqhealth.com'), ('kno2fy.com'), ('max.md'), ('maxmddirect.com'),
    ('medallies.com'), ('medicity.net'), ('myemradirect.com'), ('nextgenshare.com'),
    ('officeally.com'), ('officeally.io'), ('phicure.com'), ('secureexchange.net'),
    ('surescripts.net'), ('therapysecure.com'), ('updox.com'), ('veradigmdirect.net')
)
SELECT c.npi, c.registrable_domain, p.entity_type, c.endpoint_types, c.npi_count,
  c.npi_count >= 50 AS shared_domain,
  c.registrable_domain IN (SELECT domain FROM vendors) AS is_known_vendor
FROM counted c
-- The grain relies on providers having one row per NPI; a duplicate would repeat (npi, registrable_domain).
LEFT JOIN read_parquet('{{parquet}}/providers.parquet') p USING (npi)
