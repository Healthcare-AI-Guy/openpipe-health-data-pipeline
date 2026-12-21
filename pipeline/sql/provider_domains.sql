-- Web domains per NPI, from the electronic endpoints in NPPES (Direct addresses and URLs). Built from
-- the provider_endpoints and providers Parquet. One row per NPI and registrable domain; only endpoints
-- with format_matches are used.
--   registrable_domain = the last two labels of the host, lower-cased, without a trailing dot. This is
--                        a deliberate simplification, not the public suffix list: a host under a
--                        two-part suffix such as example.co.uk reduces to co.uk.
--   shared_domain      = 50 or more NPIs expose the domain, so it does not identify one provider.
--   is_known_vendor    = the domain is on the hand-kept list below of EHR, secure-messaging and
--                        clearinghouse vendors. The list favors precision; an unlisted domain is not
--                        thereby the provider's own.
WITH hosts AS (
  -- A URL can carry an e-mail address in its path, so test for a scheme before looking for '@'.
  SELECT npi, endpoint_type,
    rtrim(lower(CASE WHEN endpoint LIKE '%://%'
      THEN regexp_extract(endpoint, '://(?:[^/?#]*@)?([^/?#:]*)', 1)
      ELSE split_part(endpoint, '@', 2) END), '.') AS host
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
vendors(domain) AS (
  VALUES
    ('abilitynetwork.com'), ('allscriptsdirect.net'), ('athenahealth.com'), ('carecloud.com'),
    ('cernerdirect.com'), ('cernerhs.com'), ('cobius.com'), ('direct-ci.com'), ('directnppes.com'),
    ('drchrono.com'), ('eclinicaldirectplus.com'), ('eclinicalweb.com'), ('epichosted.com'),
    ('inpriva.com'), ('iqhealth.com'), ('kno2fy.com'), ('max.md'), ('maxmddirect.com'),
    ('medallies.com'), ('myemradirect.com'), ('nextgenshare.com'), ('officeally.com'),
    ('officeally.io'), ('phicure.com'), ('secureexchange.net'), ('surescripts.net'), ('updox.com'),
    ('veradigmdirect.net')
)
SELECT c.npi, c.registrable_domain, p.entity_type, c.endpoint_types, c.npi_count,
  c.npi_count >= 50 AS shared_domain,
  c.registrable_domain IN (SELECT domain FROM vendors) AS is_known_vendor
FROM counted c
LEFT JOIN read_parquet('{{parquet}}/providers.parquet') p USING (npi)
