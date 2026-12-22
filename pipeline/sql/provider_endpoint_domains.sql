-- Domains OBSERVED in the electronic endpoints NPPES lists for each provider (Direct addresses and URLs).
-- Built from the provider_endpoints and providers Parquet; one row per NPI and domain tail. A domain here
-- is one seen in a provider's listed endpoints, NOT a claim that the provider owns that website: an
-- endpoint often points at an EHR, HIE or secure-messaging vendor, or at a shared health-system host.
--   domain_tail      = the last two labels of the host, lower-cased, without a trailing dot. A deliberate
--                      simplification, NOT the public suffix list, so a host under a two-part suffix such
--                      as clinic.example.co.uk reduces to the tail 'co.uk', not 'example.co.uk'.
--   shared_domain    = 50 or more NPIs use the domain tail. It does not mean vendor: a large health system
--                      (kp.org) trips it as a vendor does. It is a caution against mapping the tail back
--                      to a single organisation, not a verdict on whose domain it is.
--   is_known_vendor  = the domain tail is on the hand-kept list below of EHR, HIE, secure-messaging,
--                      clearinghouse and health-data vendors. The list favors precision; an unlisted tail
--                      is not thereby the provider's own.
-- Only endpoints with format_matches are used. To explore a known organisation's endpoint domains, look up
-- its rows by npi: tails with is_known_vendor false are candidates for its own, and shared_domain only
-- warns that a candidate is widely shared.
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
  SELECT npi, endpoint_type, array_to_string(str_split(host, '.')[-2:], '.') AS domain_tail
  FROM hosts
),
per_npi AS (
  SELECT npi, domain_tail,
    array_to_string(list(DISTINCT endpoint_type ORDER BY endpoint_type), ',') AS endpoint_types
  FROM domains
  -- Two labels of host-name characters and at least one letter: drops bare host names, localhost,
  -- IP addresses and typos such as a comma for a dot.
  WHERE regexp_full_match(domain_tail, '[\p{L}\p{N}_-]+[.][\p{L}\p{N}_-]+')
    AND regexp_matches(domain_tail, '\p{L}')
  GROUP BY 1, 2
),
counted AS (
  SELECT *, CAST(count(*) OVER (PARTITION BY domain_tail) AS INTEGER) AS npi_count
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
SELECT c.npi, c.domain_tail, p.entity_type, c.endpoint_types, c.npi_count,
  c.npi_count >= 50 AS shared_domain,
  c.domain_tail IN (SELECT domain FROM vendors) AS is_known_vendor
FROM counted c
-- The grain relies on providers having one row per NPI; a duplicate would repeat (npi, domain_tail).
LEFT JOIN read_parquet('{{parquet}}/providers.parquet') p USING (npi)
