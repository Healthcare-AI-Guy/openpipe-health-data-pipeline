/**
 * FDA NDC Directory, plus every product it has dropped since we started keeping them. The FDA removes a product when it
 * is discontinued, but Medicaid still reports its past prescriptions, which would lose their drug and labeler names.
 *
 *   raw/fda_ndc.zip             the directory as published
 *   raw/fda_ndc/names.parquet   one row per labeler+product code: today's entry, else the last one we saw
 *
 * FDA_NDC_NAMES is where the names are kept between downloads (never emptied with the raw files).
 */
import { DuckDBInstance } from "@duckdb/node-api";
import { execFileSync } from "node:child_process";
import { copyFileSync, existsSync, mkdirSync, renameSync, rmSync } from "node:fs";
import { dirname, join } from "node:path";
import { RAW } from "../sources";

const data = process.env.PIPELINE_DATA_DIR ?? ".data";
const zip = join(data, "raw/fda_ndc.zip");
const out = join(data, "raw/fda_ndc/names.parquet");
const kept = process.env.FDA_NDC_NAMES ?? join(data, "inputs/fda_ndc_names.parquet");
const json = `${zip}.json`;
for (const file of [out, kept]) mkdirSync(dirname(file), { recursive: true });
if (!existsSync(zip)) {
  execFileSync("curl", ["-fsSL", "--retry", "5", "-o", `${zip}.part`, RAW.fda_ndc.url]);
  renameSync(`${zip}.part`, zip);
}
execFileSync("sh", ["-c", `unzip -p "$1" 'drug-ndc-*.json' > "$2"`, "_", zip, json]);

const db = await (await DuckDBInstance.create(":memory:", { threads: "4", memory_limit: "4GB" })).connect();
await db.run(`CREATE TABLE today AS SELECT
    lpad(split_part(r.product_ndc, '-', 1), 5, '0') || lpad(split_part(r.product_ndc, '-', 2), 4, '0') AS ndc9,
    trim(r.brand_name) AS brand_name,
    trim(r.generic_name) AS generic_name,
    trim(r.labeler_name) AS labeler,
    list_aggregate(list_sort(list_transform(r.active_ingredients, lambda x: x.name)), 'string_agg', '/') AS ingredients
  -- The file is one JSON object of about 250 MB. A limit near 2 GB makes DuckDB issue a read that macOS rejects.
  FROM (SELECT unnest(results) AS r FROM read_json('${json}', maximum_object_size = 1000000000))
  WHERE r.brand_name IS NOT NULL OR r.generic_name IS NOT NULL
  QUALIFY row_number() OVER (PARTITION BY ndc9 ORDER BY r.product_ndc, r.brand_name NULLS LAST, r.generic_name NULLS LAST, r.labeler_name NULLS LAST, r.product_id) = 1`);
rmSync(json);
const count = async (sql: string) => Number((await db.runAndReadAll(`SELECT count(*) AS n FROM ${sql}`)).getRowObjects()[0].n);
const today = await count("today");
if (today < 50_000) throw new Error(`The FDA directory has only ${today} products`);
const dropped = existsSync(kept) ? `SELECT * FROM read_parquet('${kept}') ANTI JOIN today USING (ndc9)` : "SELECT * FROM today WHERE false";
await db.run(`COPY (SELECT * FROM (SELECT * FROM today UNION ALL ${dropped}) ORDER BY ndc9) TO '${out}.part' (FORMAT parquet, COMPRESSION zstd)`);
console.log(`FDA directory: ${today} products, and ${(await count(`read_parquet('${out}.part')`)) - today} it no longer lists`);
copyFileSync(`${out}.part`, `${kept}.part`);
renameSync(`${kept}.part`, kept);
renameSync(`${out}.part`, out);
