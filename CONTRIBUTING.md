# Contributing to Openpipe Health

For a data error, [open a data report](https://github.com/Healthcare-AI-Guy/openpipe-health-data-pipeline/issues/new?template=data-problem.yml) with the table, release ID, public identifier and expected result. A short query and a link to the original source help us reproduce it. Use [private reporting](SECURITY.md) for security concerns.

## Run the pipeline

Install Bun, Git, curl and unzip. From a clean checkout run the same checks as CI.

```sh
bun install --frozen-lockfile
bun test
bun run build --only hospitals,hospital_owners,optouts
```

These commands need no Openpipe account. The build downloads CMS files and checks the results. Each build writes a report to `.data/parquet/quality.json`. For a complete warehouse, `bun run quality` checks all tables and joins. Use separate `PIPELINE_DATA_DIR` directories when comparing a snapshot with a rebuild.

## Submit a change

1. Keep the SQL in `pipeline/sql/` in sync with its inputs in `pipeline/sources.ts`, its columns in `pipeline/schema.json` and its joins in `pipeline/relationships.ts`. Define the meaning of one row and its key.
2. For a new source, link its publisher, release date and reuse terms. Explain how you handle missing values, suppressed cells, ties and unmatched records.
3. Run `bun test` and rebuild the affected tables. Include before and after counts and a small reproducible example. Keep raw files, generated data, credentials and private records out of Git.

Please follow the [code of conduct](CODE_OF_CONDUCT.md).
