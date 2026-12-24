# Openpipe Health data pipeline

Public source of the 149 tables on [openpipe.health](https://openpipe.health). `bun install --frozen-lockfile && bun test`, then `bun run build --only <table>`.

**Adding a dataset:** write `pipeline/sql/<table>.sql`, add its source and dataset entries to `pipeline/sources.ts`, its columns and key to `pipeline/schema.json` and its joins to `pipeline/relationships.ts`. Build it twice and check that both runs return the same rows: settle ties explicitly, never with `any_value`, `first` or a bare `mode`. State in the pull request the publisher, reuse terms, update frequency and whether the URL changes with each release. After a merge, maintainers add it to the hosted pipeline, which checks the source on a schedule and publishes new versions; see [CONTRIBUTING.md](CONTRIBUTING.md#what-happens-after-a-dataset-is-merged).

Do not edit the block between `refresh pins` comments in `pipeline/sources.ts`: the hosted pipeline maintains it. Keep raw files, generated data and credentials out of Git.
