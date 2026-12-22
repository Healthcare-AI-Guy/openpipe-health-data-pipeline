# provider_domains Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a `provider_domains` table that maps each NPI to the web domain(s) it exposes in the existing `provider_endpoints` data, with honest flags for vendor domains and shared domains.

**Architecture:** One derived SQL table (`pipeline/sql/provider_domains.sql`) that reads the `provider_endpoints` and `providers` Parquet files, extracts and normalises the registrable domain from each endpoint, groups to one row per `(npi, registrable_domain)`, and attaches `is_known_vendor` (from a curated inline list) and `shared_domain` (a count-based collision warning). Wired as a derived dataset in `sources.ts` and described in `schema.json`; validated by the repo's own `quality.ts`.

**Tech Stack:** Bun, DuckDB (`@duckdb/node-api`), SQL. No new dependencies.

**Spec:** `DESIGN-provider-domains.md` (repo root; not part of the upstream PR)

## Global Constraints

- Pure derived table: no new download, no new fetcher, no change to any existing table or SQL file. (spec: Out of scope)
- Reads only `{{parquet}}/provider_endpoints.parquet` and `{{parquet}}/providers.parquet`. (spec: How it works)
- Grain and primary key: `(npi, registrable_domain)`. (spec: Columns)
- `registrable_domain` = the host's last two dot-labels, lower-cased, no trailing dot; documented as a deliberate simplification, not a full public-suffix list. Do **not** strip subdomains by name. (spec: How it works, My calls)
- Include both organisations and individuals; `entity_type` comes from a LEFT JOIN to `providers` and may be null. (spec: My calls)
- Curated EHR/messaging vendor list lives inline in the SQL. (spec: My calls)
- `shared_domain` threshold = 50 distinct NPIs. (spec: My calls)
- Dataset entry follows the derived-table pattern: `raw: []`, `after: ["provider_endpoints", "providers"]`, `gold: false`, `publisher: "Openpipe Health (derived from CMS)"`, `url: RAW.nppes.url`, `sort: "registrable_domain, npi"`. (confirmed against `rollup_specialty_state`)

## Review Focus

- **Malformed/unusable endpoints** (no `@` and no scheme, bare hostname with no dot, IP-address or `localhost` host): must be excluded, never produce a garbage domain. Covered by Task 1 test `excludes_unusable_endpoints`.
- **Case and trailing dots** (`DIRECT.UWHEALTH.ORG.`): must normalise to `uwhealth.org`. Covered by Task 1 test `normalises_case_and_trailing_dot`.
- **Deep subdomains** (`careepicwest.kp.org`, `visn8.va.gov`): must reduce to `kp.org` / `va.gov` by last-two-labels, not keep the subdomain. Covered by Task 1 test `reduces_to_registrable_domain`.
- **One NPI, same domain, several endpoint types**: must collapse to a single row with `endpoint_types` aggregated (e.g. `DIRECT,FHIR`), not duplicate rows. Covered by Task 1 test `grain_is_unique_per_npi_domain`.
- **Row-level consistency of domain-wide fields**: every row of a domain carries the same `npi_count`, and `shared_domain = (npi_count >= 50)`. Covered by Task 1 test `shared_domain_matches_npi_count`.

---

### Task 1: The `provider_domains` table (SQL + wiring + schema)

**Files:**
- Create: `pipeline/sql/provider_domains.sql`
- Modify: `pipeline/sources.ts` (add one derived dataset entry in the NPPES area)
- Modify: `pipeline/schema.json` (add one table entry)
- Test: `test/provider_domains.test.ts` (standalone Bun + `@duckdb/node-api` harness; runs the real SQL file against the published snapshot Parquet over HTTP; kept in our branch, not necessarily sent upstream)

**Interfaces:**
- Consumes: published Parquet at
  `https://data.openpipe.health/releases/<data_version>/provider_endpoints.parquet`
  and `.../providers.parquet` (resolve `<data_version>` from
  `https://data.openpipe.health/latest.json`).
- Produces: a DuckDB relation with columns
  `npi BIGINT, registrable_domain TEXT, entity_type CHAR(1), endpoint_types TEXT, npi_count INTEGER, shared_domain BOOLEAN, is_known_vendor BOOLEAN`,
  one row per `(npi, registrable_domain)`.

- [ ] **Step 1: Write the failing test**

The harness reads `pipeline/sql/provider_domains.sql`, replaces every
`{{parquet}}/` with the release base URL, runs it with `INSTALL/LOAD httpfs`,
and registers the result as a view `pd`. Assertions:

```
reduces_to_registrable_domain:
  no registrable_domain contains more than one '.' beyond the final label
  → SELECT count(*) FROM pd WHERE len(str_split(registrable_domain,'.')) <> 2  == 0
  AND a known deep host resolves: 'kp.org' present, 'careepicwest.kp.org' absent.

normalises_case_and_trailing_dot:
  SELECT count(*) FROM pd WHERE registrable_domain <> lower(registrable_domain)
     OR registrable_domain LIKE '%.'  == 0

excludes_unusable_endpoints:
  SELECT count(*) FROM pd
   WHERE registrable_domain IS NULL
      OR registrable_domain NOT LIKE '%.%'
      OR regexp_full_match(registrable_domain,'[0-9.]+')   -- pure-IP
      OR registrable_domain IN ('localhost')               == 0

grain_is_unique_per_npi_domain:
  SELECT count(*) FROM (SELECT npi,registrable_domain FROM pd
     GROUP BY 1,2 HAVING count(*)>1)  == 0
  AND endpoint_types for a multi-type NPI/domain contains a comma where expected.

shared_domain_matches_npi_count:
  SELECT count(*) FROM pd WHERE shared_domain <> (npi_count >= 50)  == 0
  AND every row of a domain shares one npi_count:
  SELECT count(*) FROM (SELECT registrable_domain FROM pd
     GROUP BY 1 HAVING count(DISTINCT npi_count)>1)  == 0

vendor_flagging:
  'epichosted.com' and 'athenahealth.com' rows have is_known_vendor = true
  'kp.org' and 'vumc.org' rows have is_known_vendor = false
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `bun test test/provider_domains.test.ts`
Expected: FAIL — `pipeline/sql/provider_domains.sql` does not exist.

- [ ] **Step 3: Write `pipeline/sql/provider_domains.sql`**

Approach (the signature/tests do not fix the SQL, so this is the algorithm):
1. CTE `ep`: from `read_parquet('{{parquet}}/provider_endpoints.parquet')` keep
   `format_matches` rows; derive `host` = `split_part(endpoint,'@',2)` when the
   endpoint contains `@`, else the host of the URL
   (`regexp_replace` to drop `scheme://` then everything from the first `/` or `:`).
   Lower-case; strip a trailing `.`.
2. CTE `dom`: `registrable_domain` = last two labels of `host`
   (`array_to_string((str_split(host,'.'))[greatest(1,len(str_split(host,'.'))-1):], '.')`).
   Keep only rows where the result has exactly two non-empty labels, contains a
   letter (drops pure-IP), and is not `localhost`.
3. CTE `per_npi`: `GROUP BY npi, registrable_domain`, aggregate
   `endpoint_types = array_to_string(list(DISTINCT endpoint_type ORDER BY endpoint_type), ',')`.
4. CTE `counts`: `npi_count = count(DISTINCT npi) OVER (PARTITION BY registrable_domain)`.
5. Inline curated `vendors(domain)` as a `VALUES` list (~100 entries: epichosted.com,
   athenahealth.com, cernerdirect.com, direct-ci.com, officeally.io, nextgenshare.com,
   allscriptsdirect.net, eclinicaldirectplus.com, updox.com, maxmddirect.com, …).
6. Final SELECT joins `providers` (LEFT JOIN on npi for `entity_type`) and the
   vendor list; computes `shared_domain = npi_count >= 50`,
   `is_known_vendor = registrable_domain IN vendors`.
   Column order and types per the Produces block. Add a leading comment block
   documenting source, grain, and the last-two-labels simplification (house style).

- [ ] **Step 4: Add the dataset entry to `pipeline/sources.ts`**

A standalone `d({ ... })` near the other NPPES-derived tables, with exactly the
values in Global Constraints (`raw: []`, `after: ["provider_endpoints","providers"]`,
`gold: false`, `title: "Provider web domains, derived from NPPES electronic endpoints"`,
`version: "November 2026 V2"`, `dataYear: 2026`).

- [ ] **Step 5: Add the table entry to `pipeline/schema.json`**

```json
{ "name": "provider_domains",
  "primaryKey": ["npi", "registrable_domain"],
  "required": ["npi", "registrable_domain"],
  "columns": { "npi": "bigint", "registrable_domain": "text",
    "entity_type": "char(1)", "endpoint_types": "text",
    "npi_count": "integer", "shared_domain": "boolean", "is_known_vendor": "boolean" } }
```

- [ ] **Step 6: Run the test to verify it passes**

Run: `bun test test/provider_domains.test.ts`
Expected: PASS (all assertions).

- [ ] **Step 7: Commit**

```bash
git add pipeline/sql/provider_domains.sql pipeline/sources.ts pipeline/schema.json test/provider_domains.test.ts
git commit -m "feat: add provider_domains table derived from provider_endpoints"
```

---

### Task 2: Build and validate against real published data end-to-end

Proves the table builds through the actual pipeline and passes the repo's own
quality checks — not just the standalone harness.

**Files:** none (verification only).

**Interfaces:**
- Consumes: Task 1's SQL, `sources.ts`, and `schema.json` entries.

- [ ] **Step 1: Stage the two input Parquet files**

Download `provider_endpoints.parquet` and `providers.parquet` from the current
release (`latest.json` → release path) into `.data/parquet/`, so the derived
build can read them without a full source rebuild.

- [ ] **Step 2: Build the table through the pipeline**

Run: `bun run build --only provider_domains`
Expected: writes `.data/parquet/provider_domains.parquet` with no error.

- [ ] **Step 3: Run the repo's quality checks for this table**

Run: `bun run quality` (or the `checkQuality(..., ["provider_domains"])` path).
Expected: PASS — columns, types, required/not-null, and the
`(npi, registrable_domain)` key all validate against `schema.json`.

- [ ] **Step 4: Sanity-check the headline query**

Run a DuckDB query:
`SELECT registrable_domain, npi_count FROM '.data/parquet/provider_domains.parquet'
 WHERE entity_type='O' AND NOT is_known_vendor AND NOT shared_domain
 ORDER BY npi_count DESC LIMIT 20;`
Expected: recognisable own-domains of health systems, no obvious vendor domains.

- [ ] **Step 5: Commit any fixes** (only if Steps 2–4 surfaced a correction to Task 1's files; otherwise nothing to commit).
