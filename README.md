# Openpipe Health Data

![Openpipe game: two to five coins](https://github.com/user-attachments/assets/01c57828-07d9-4539-b306-b24d0c926b65)



**Open-source healthcare data infrastructure.** Build a warehouse with 106.9 million US healthcare records across 108 tables, or query individual files without an account.

We join hospital, clinician, ownership and Medicare records so you don’t have to scrape CMS. Every table has a [SQL query](pipeline/sql) and a [source definition](pipeline/sources.ts). Run them locally, change the joins or use our free hosted API with your own app or AI agent.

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
| Reproduce the homepage release | `bun run snapshot --only hospitals --release 395ce4990c80a5c5021aae036c155b6cf642b7e5e7e8f28c118ca717864f3a55` |
| Rebuild selected tables and their dependencies | `bun run build --only hospitals,hospital_quality` |
| Process all sources | `bun run build` |

The published snapshot takes about 2 GB. The pipeline checks each SHA-256 checksum. The [release manifest](https://data.openpipe.health/releases/395ce4990c80a5c5021aae036c155b6cf642b7e5e7e8f28c118ca717864f3a55/manifest.json) records the source, version, file size, row count and checksum for each file. DuckDB creates one view for each of the 108 primary tables. Two additional files index Part D prescriptions.

A full source build uses an 8 GB DuckDB memory limit by default and needs tens of gigabytes of disk space for raw files and intermediate results. Publishers can replace files, remove URLs or update their APIs. The pipeline caches downloads under `.data/raw`. Set `PIPELINE_DATA_DIR` to a new directory to start fresh or keep two versions side by side. Use `PIPELINE_MEMORY` and `PIPELINE_THREADS` to tune DuckDB.

By default the build downloads all five verified IRS Form 990 tables, including `hospital_990_filings`, which identifies each return and its Schedule H coverage. To rebuild them locally, set `PHILANTHROPIA_HOSPITALS` to the directory containing the [four base extracts](pipeline/fetch/irs990-hospitals.ts) and `hospital_990_filings.parquet`. If the filings file is missing, the pipeline derives it from the full Philanthropia data directory. The upstream IRS XML parser is separate.

## Which Texas hospitals reported the most beds?

CMS publishes names and locations in enrollment files and bed counts in cost reports. We match the records by CMS Certification Number (CCN). The [hospitals table](https://openpipe.health/docs/data/tables/#hospitals) gives you one row per CCN.

Paste this into [DuckDB](https://duckdb.org/) to query the [homepage example](https://openpipe.health/#product) without installing the pipeline. For a local query, open `.data/openpipe.duckdb` and replace `read_parquet(...)` with `hospitals`.

```sql
SELECT name, city, beds, fiscal_year_end, ccn
FROM read_parquet('https://data.openpipe.health/releases/395ce4990c80a5c5021aae036c155b6cf642b7e5e7e8f28c118ca717864f3a55/hospitals.parquet')
WHERE state = 'TX' AND beds IS NOT NULL
ORDER BY beds DESC, ccn
LIMIT 5;
```

The first result is Methodist Hospital in San Antonio, with 1,863 beds for the fiscal year ending June 30, 2025. The reporting dates vary by hospital. Change `'TX'` to another state or add a filter on `fiscal_year_end` to compare a single period.

## Check the source

This query uses a [specific release](https://data.openpipe.health/releases/395ce4990c80a5c5021aae036c155b6cf642b7e5e7e8f28c118ca717864f3a55/manifest.json) so you can reproduce the result. For newer data, start with [latest.json](https://data.openpipe.health/latest.json). Each manifest lists the original publisher, source URL, version, row count and SHA-256 checksum for each file. Check the publisher’s terms before reusing a dataset.

## Sources and license

Cite the original source and release ID. Check the terms for your use and destination before redistribution, including in commercial products and APIs.

### Third-party data rights

Openpipe Health’s pipeline software is licensed under [MIT](LICENSE). Third-party datasets, classifications, terminology and associated descriptions remain subject to their respective owners’ intellectual property rights and licensing requirements.

Openpipe Health is an independent healthcare data platform. Procedure identifiers and associated utilization statistics are derived from publicly available CMS datasets for informational and analytical purposes. Openpipe Health is neither affiliated with nor endorsed by the American Medical Association or CMS. CPT® is a registered trademark of the American Medical Association. No rights to proprietary terminology are granted or implied.

CPT content and the Health Care Provider Taxonomy Code Set are subject to separate licensing requirements. Openpipe Health does not grant independent sublicensing rights to these materials.

- **Procedure codes.** The [CMS data dictionary](https://data.cms.gov/sites/default/files/2025-03/bbb1e50e-5ba8-42ed-b072-18368b6f37f9/MUP_PHY_RY25_20250312_DD_PRV_SVC_508.pdf#page=2) identifies AMA content in HCPCS Level I codes and descriptions, including the descriptions used in `hcpcs`. Review the [AMA licensing requirements](https://www.ama-assn.org/practice-management/cpt/cpt-licensing-frequently-asked-questions-faqs) for CPT data and derived products.
- **Provider taxonomy.** The American Medical Association holds copyright in the Health Care Provider Taxonomy on behalf of NUCC. `nucc_taxonomy` and provider specialty fields use this code set. Preserve required notices and review the [distribution conditions](https://nucc.org/index.php/nucc-structure-mainmenu-36/contact-us-mainmenu-34?id=111) and [commercial license process](https://nucc.org/index.php/code-sets-mainmenu-41/provider-taxonomy-mainmenu-40).

## Help improve the data

| What you found | Where to share it |
| --- | --- |
| A wrong number or missing record | [Report a data problem](https://github.com/Healthcare-AI-Guy/openpipe-health-data-pipeline/issues/new?template=data-problem.yml) with the table, release and public record ID |
| A pipeline, API or MCP bug | [File a bug](https://github.com/Healthcare-AI-Guy/openpipe-health-data-pipeline/issues/new?template=bug.yml) |
| A question about a query | [Ask the community](https://github.com/Healthcare-AI-Guy/openpipe-health-data-pipeline/discussions/categories/q-a) |
| A source we should add | [Suggest a dataset](https://github.com/Healthcare-AI-Guy/openpipe-health-data-pipeline/discussions/categories/ideas) |
| A query, dashboard or tool you made | [Show what you built](https://github.com/Healthcare-AI-Guy/openpipe-health-data-pipeline/discussions/categories/show-and-tell) |

For account questions, email [support@openpipe.health](mailto:support@openpipe.health). Keep API keys, patient information and private records out of public posts.
