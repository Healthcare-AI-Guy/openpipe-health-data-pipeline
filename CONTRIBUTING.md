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

## What happens after a dataset is merged

1. **Review.** A maintainer checks the source, its reuse terms and the SQL, then brings the dataset into the hosted pipeline. A nightly check reports any query here that the hosted pipeline does not have yet, so a merged dataset is not forgotten.
2. **Schedule.** Every source gets a check schedule, daily or weekly. A test fails if one has none.
3. **Updates.** When the publisher releases new data, the table is rebuilt and checked for its columns, keys and row count, then published to the API, MCP and Parquet downloads. If a check fails, the last good version stays up.
4. **Status.** The dataset appears on the [status page](https://openpipe.health/status) with its last update and last source check. New source versions are committed back to this repository.

To make this quick, tell us in the pull request how often the publisher updates the file, and whether its URL stays the same or changes with each release.

Please follow the [code of conduct](CODE_OF_CONDUCT.md).
