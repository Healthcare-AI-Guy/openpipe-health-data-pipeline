# Openpipe Health Data

![Openpipe game: two to five coins](https://github.com/user-attachments/assets/01c57828-07d9-4539-b306-b24d0c926b65)

**Open-source healthcare data pipeline.** Build a US healthcare warehouse with 150 tables, or query individual files without an account.

We join clinician, hospital, ownership, Medicare, Medicaid and Marketplace records so you don’t have to scrape CMS. Every table has a [SQL query](pipeline/sql) and a [source definition](pipeline/sources.ts). Run them locally, change the joins or use our free hosted API with your own app or AI agent.

[Data catalog](https://openpipe.health/docs/data/datasets/) · [Columns and joins](https://openpipe.health/docs/data/tables/) · [Download Parquet](https://openpipe.health/docs/data/bulk-downloads/) · [REST API](https://openpipe.health/docs/quickstart/) · [MCP](https://openpipe.health/docs/mcp/) · [AI agent guide](https://openpipe.health/docs/agents/)

## Get started

Install [Bun](https://bun.sh/), Git, curl and unzip on Linux or macOS.

```sh
git clone https://github.com/Healthcare-AI-Guy/openpipe-health-data-pipeline.git
cd openpipe-health-data-pipeline
bun install --frozen-lockfile
bun run snapshot
```

Open `.data/openpipe.duckdb` in [DuckDB](https://duckdb.org/). The views read the files in `.data/parquet/` directly, so keep that directory in place. The download requires no API key or database server.

## Rebuild from the source files

| Goal | Command |
| --- | --- |
| Join enrollment, cost reports and ownership from CMS with [hospitals.sql](pipeline/sql/hospitals.sql) | `bun run build --only hospitals` |
| Reproduce the homepage release | `bun run snapshot --only hospitals --release c204d427df8d261ca5141bda0717c567b925e2ef63794e077aafc81f43e50b49` |
| Rebuild selected tables and their dependencies | `bun run build --only hospitals,hospital_quality` |
| Process all sources | `bun run build` |

The published snapshot contains 153 Parquet files totaling 3.88 GB. The pipeline checks each SHA-256 checksum. The [release manifest](https://data.openpipe.health/releases/c204d427df8d261ca5141bda0717c567b925e2ef63794e077aafc81f43e50b49/manifest.json) records the source, version, file size, row count and checksum for each file. DuckDB creates one view for each of the 144 primary tables. Six extra files speed up queries for Marketplace plans, Part D prescriptions, Medicaid enrollment and provider practice locations.

The current source build covers 150 tables, including two derived Marketplace tables. It uses an 8 GB DuckDB memory limit by default and needs tens of gigabytes of disk space. North Carolina filings require `pdftotext`. SEC Form D needs `SEC_USER_AGENT` set to your name and email. For 340B, install Chromium or set `HRSA_340B_EXPORT` to the [HRSA covered entity JSON export](https://340bopais.hrsa.gov/Reports) ZIP file. Publishers can replace files, remove URLs or update their APIs. The pipeline caches downloads under `.data/raw`. Set `PIPELINE_DATA_DIR` to a new directory to start fresh or keep two versions side by side. Use `PIPELINE_MEMORY` and `PIPELINE_THREADS` to tune DuckDB.

### Marketplace networks

For the 2025–2027 directories, run `bun run snapshot --only marketplace_networks,marketplace_network_members`. To rebuild from source, run `bun run build --only marketplace_networks`. Start with `marketplace_networks` to see plan coverage. A network with zero matched plans has no usable directory in this build.

Use `marketplace_network_members` for one NPI per network and year. This example counts unique active individuals in the same state as their plan, even if several networks list them.

```sql
SELECT m.state, count(DISTINCT m.npi) AS individuals
FROM marketplace_network_members m
WHERE m.year = 2026 AND m.practice_state = m.state
  AND m.registry_status = 'active' AND m.provider_kind = 'individual'
  AND NOT m.dental_only AND NOT m.optumrx_only
GROUP BY m.state
ORDER BY individuals DESC, m.state;
```

For network names, join `marketplace_networks` on `(year, state, issuer_id, network_id)`. For a specific plan, join `marketplace_providers` to `marketplace_plans` on `(year, plan_id)`. Never infer every plan from network membership. Directories can be incomplete or out of date, and coverage varies by year. Keep the [table definitions](https://openpipe.health/docs/data/tables/#marketplace_networks) with your analysis.

### Data quality

Run `bun run quality` on a complete build to verify keys, types, ownership summaries and relationships. The report in `.data/parquet/quality.json` distinguishes required joins from partial coverage.

The [22 December quality report](https://data.openpipe.health/releases/c204d427df8d261ca5141bda0717c567b925e2ef63794e077aafc81f43e50b49/quality.json) covers all 147 tables. The pipeline aggregates ownership records across every enrollment for a hospital and uses the CMS owner ID to resolve equal stakes. Facilities keep their rows with invalid NPIs set to NULL. Opt-outs and pending enrollments require valid NPIs, so rows with invalid keys and their related signals are excluded. Historical snapshots preserve their original data and can fail the stricter checks.

### Rebuild the five Form 990 tables

By default the build downloads all five verified IRS Form 990 tables, including `hospital_990_filings`, which identifies each return and its Schedule H coverage. To rebuild them locally, set `PHILANTHROPIA_HOSPITALS` to the directory containing the [four base extracts](pipeline/fetch/irs990-hospitals.ts) and `hospital_990_filings.parquet`. If the filings file is missing, the pipeline derives it from the full Philanthropia data directory. The upstream IRS XML parser is separate.

If you have the separate `openpipe-irs-inputs-2026-12-20.zip` bundle of five intermediate extracts, put it in the repository root and run these commands to reproduce the transformations without a Philanthropia checkout.

```sh
echo "17f601bd0468eb877a9d5da826a9744267d4df70c3aa0816dd57a874a3aa67db  openpipe-irs-inputs-2026-12-20.zip" | shasum -a 256 -c -
unzip openpipe-irs-inputs-2026-12-20.zip -d .data/irs-inputs
PHILANTHROPIA_HOSPITALS="$PWD/.data/irs-inputs" PIPELINE_DATA_DIR="$PWD/.data/irs-rebuild" \
  bun run build --only hospital_990,hospital_990_people,hospital_990_bonds,hospital_990_facilities,hospital_990_filings
```

## Which Texas hospitals reported the most beds?

CMS publishes names and locations in enrollment files and bed counts in cost reports. We match the records by CMS Certification Number (CCN). The [hospitals table](https://openpipe.health/docs/data/tables/#hospitals) gives you one row per CCN.

Paste this into [DuckDB](https://duckdb.org/) to query the [homepage example](https://openpipe.health/#product) without installing the pipeline. For a local query, open `.data/openpipe.duckdb` and replace `read_parquet(...)` with `hospitals`.

```sql
SELECT name, city, beds, fiscal_year_end, ccn
FROM read_parquet('https://data.openpipe.health/releases/c204d427df8d261ca5141bda0717c567b925e2ef63794e077aafc81f43e50b49/hospitals.parquet')
WHERE state = 'TX' AND beds IS NOT NULL
ORDER BY beds DESC, ccn
LIMIT 5;
```

The first result is Methodist Hospital in San Antonio, with 1,863 beds for the fiscal year ending June 30, 2025. The reporting dates vary by hospital. Change `'TX'` to another state or add a filter on `fiscal_year_end` to compare a single period.

## Check the source

This query uses a [specific release](https://data.openpipe.health/releases/c204d427df8d261ca5141bda0717c567b925e2ef63794e077aafc81f43e50b49/manifest.json) so you can reproduce the result. For newer data, start with [latest.json](https://data.openpipe.health/latest.json). Each manifest lists the original publisher, source URL, version, row count and SHA-256 checksum for each file. Check the publisher’s terms before reusing a dataset.

## Sources and license

Cite the original source and release ID. Check the terms for your use and destination before redistribution, including in commercial products and APIs.

### Third-party data rights

Openpipe Health’s pipeline software is licensed under [MIT](LICENSE). Third-party datasets, classifications, terminology and associated descriptions remain subject to their respective owners’ intellectual property rights and licensing requirements.

Openpipe Health is an independent healthcare data platform. Procedure identifiers and associated utilization statistics are derived from publicly available CMS datasets for informational and analytical purposes. Openpipe Health is neither affiliated with nor endorsed by the American Medical Association or CMS. CPT® is a registered trademark of the American Medical Association. No rights to proprietary terminology are granted or implied.

CPT content and the Health Care Provider Taxonomy Code Set are subject to separate licensing requirements. Openpipe Health does not grant independent sublicensing rights to these materials.

- **Procedure codes.** The [CMS data dictionary](https://data.cms.gov/sites/default/files/2025-03/bbb1e50e-5ba8-42ed-b072-18368b6f37f9/MUP_PHY_RY25_20250312_DD_PRV_SVC_508.pdf#page=2) identifies AMA content in HCPCS Level I codes and descriptions, including the descriptions used in `hcpcs`. Review the [AMA licensing requirements](https://www.ama-assn.org/practice-management/cpt/cpt-licensing-frequently-asked-questions-faqs) for CPT data and derived products.
- **Provider taxonomy.** The American Medical Association holds copyright in the Health Care Provider Taxonomy on behalf of NUCC. `nucc_taxonomy` and provider specialty fields use this code set. Preserve required notices and review the [distribution conditions](https://nucc.org/index.php/nucc-structure-mainmenu-36/contact-us-mainmenu-34?id=111) and [commercial license process](https://nucc.org/index.php/code-sets-mainmenu-41/provider-taxonomy-mainmenu-40).

## Help improve the data

See the [contribution guide](CONTRIBUTING.md) for tests and the [security policy](SECURITY.md) for confidential reports.

| What you found | Where to share it |
| --- | --- |
| A wrong number or missing record | [Report a data problem](https://github.com/Healthcare-AI-Guy/openpipe-health-data-pipeline/issues/new?template=data-problem.yml) with the table, release and public record ID |
| A pipeline, API or MCP bug | [File a bug](https://github.com/Healthcare-AI-Guy/openpipe-health-data-pipeline/issues/new?template=bug.yml) |
| A question about a query | [Ask the community](https://github.com/Healthcare-AI-Guy/openpipe-health-data-pipeline/discussions/categories/q-a) |
| A source we should add | [Suggest a dataset](https://github.com/Healthcare-AI-Guy/openpipe-health-data-pipeline/discussions/categories/ideas) |
| A query, dashboard or tool you made | [Show what you built](https://github.com/Healthcare-AI-Guy/openpipe-health-data-pipeline/discussions/categories/show-and-tell) |

For account questions, email [support@openpipe.health](mailto:support@openpipe.health). Keep API keys, patient information and private records out of public posts.
