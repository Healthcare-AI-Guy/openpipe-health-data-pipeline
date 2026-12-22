# Design: a `provider_domains` table

*Working spec. Not part of the upstream pull request.*

## What this is and why

Add one new table, `provider_domains`, that maps a healthcare provider (by NPI)
to the web domain(s) they expose in public data.

Right now none of the 108 tables connect a provider to a web address, even
though the data to do it already sits in the `provider_endpoints` table
(FHIR/REST/SOAP service URLs and DIRECT secure-messaging email addresses, each
tied to an NPI). This table pulls the domain out of those endpoints, cleans it
up, and says how trustworthy it is as "this provider's own domain."

Why it's worth doing:
- It fills a real gap in the project (provider-to-web is a common thing people
  want and can't get here today).
- It is useful to us: a public-data starting point for matching an organisation
  to its website, plus a warning flag for the case where many unrelated
  providers share one domain (which is exactly the kind of thing that makes
  naive domain-matching go wrong).

## How it works (the short version)

For every endpoint in `provider_endpoints` we:

1. Pull out the host — the part after `@` for a DIRECT email, or the host out of
   a URL for the service endpoints.
2. Reduce it to the registrable domain (e.g. `careepicwest.kp.org` becomes
   `kp.org`). We take the last two labels, which is correct for essentially all
   of this US data (`.com`, `.org`, `.edu`, `.gov`). This is a known, documented
   simplification, not a full public-suffix implementation.
3. Group to one row per `(npi, registrable_domain)`.
4. Attach two honesty signals:
   - `is_known_vendor` — the domain is on a short, curated, inline list of
     electronic-messaging / EHR vendors (Epic, Oracle Health/Cerner,
     athenahealth, eClinicalWorks, NextGen, Veradigm/Allscripts, Office Ally,
     MaxMD, and the like). These are **not** the provider's own domain.
   - `shared_domain` — the domain appears for a large number of different NPIs
     (threshold fixed in the SQL, e.g. 50). This is a *collision warning*, not a
     verdict: a big real health system (Kaiser's `kp.org`) and a vendor both
     trip it, so it flags "be careful," while `is_known_vendor` is the firmer
     call.

The spike proved why we need both: a vendor domain and a large health system
look identical on how widely they're spread, so spread alone can't tell them
apart. The curated list does the firm classification; the tail of ~27,000
domains used by a single NPI needs no classification at all and is clean signal.

## Example

`provider_endpoints` row: NPI `1234567890`, DIRECT endpoint
`jsmith@direct.uwhealth.org`.

Becomes a `provider_domains` row:

| npi | registrable_domain | entity_type | endpoint_types | npi_count | shared_domain | is_known_vendor |
|-----|--------------------|-------------|----------------|-----------|---------------|-----------------|
| 1234567890 | uwhealth.org | I | DIRECT | (count for uwhealth.org) | false | false |

To find a known organisation's own domain, look it up by NPI
(`WHERE npi = ...`). Its rows with `is_known_vendor = false` are candidate own
domains. `shared_domain` only warns that a domain is widely shared, so do not map
it back to a single organisation. Do not filter it out to find own domains: that
drops large health systems such as `kp.org`.

## Columns

- `npi` (bigint)
- `registrable_domain` (text)
- `entity_type` (char(1)) — O or I, joined from `providers`
- `endpoint_types` (text) — which endpoint kinds this domain came from, e.g. `DIRECT,FHIR`
- `npi_count` (integer) — how many distinct NPIs use this domain (same for every row of a domain)
- `shared_domain` (boolean) — npi_count is at or above the threshold
- `is_known_vendor` (boolean) — domain is on the curated vendor list

Grain / primary key: `(npi, registrable_domain)`.

## Scope

**In scope**
- One new SQL file `pipeline/sql/provider_domains.sql`, derived from the existing
  `provider_endpoints` and `providers` tables (no new download, no new fetcher).
- One dataset entry in `pipeline/sources.ts`, wired like the other derived
  tables (`after: ["provider_endpoints", "providers"]`, `gold: false`).
- One schema entry in `pipeline/schema.json`.
- The curated vendor list, inline in the SQL.
- A small local DuckDB test harness that asserts the table's shape and a few
  known rows, run against the published snapshot (kept in our branch; not
  necessarily sent upstream).

**Out of scope**
- No new data source or download.
- No change to any existing table.
- No automatic "own vs vendor" classifier beyond the curated list plus the
  shared-domain warning. We do not claim to resolve domains to organisations.
- No full public-suffix list.
- No API, MCP, or docs-site changes (those live outside this repo).

**Size:** small — one SQL file plus three small wiring edits. If the vendor list
or edge cases balloon it, stop and re-scope.

**Done when:** `bun run build --only provider_domains` produces the table from
the current sources, the test harness passes against the published snapshot, and
looking up a known organisation by NPI returns its own domain among the rows with
`is_known_vendor = false`.

## Approaches considered

- **Chosen (Option A):** derive domains from `provider_endpoints`, one SQL file,
  with a curated vendor list and a shared-domain warning. Smallest surface, fits
  how the repo already builds, fills a real gap, pays us back.
- **Option B — a cross-identifier organisation spine (NPI/CCN/EIN/system):**
  more useful long-term but far more joins and judgement, a harder cold PR to
  land. Deferred.
- **Option C — a brand-new data source:** highest effort and least certain to be
  merged. Rejected for a first contribution.

## My calls (stated, change them if you disagree)

- Registrable domain = last two labels, documented as a simplification rather
  than a full public-suffix list.
- Include both organisations and individuals, with `entity_type` so either can
  be filtered. An individual's work-email domain maps them to an employer, which
  is cheap and useful.
- Vendor list lives inline in the SQL (the repo has no checked-in-reference
  mechanism, and inventing one would raise merge risk).
- `shared_domain` threshold starts at 50 NPIs, chosen from the spike; easy to
  tune.
