import { DuckDBInstance, type DuckDBConnection } from "@duckdb/node-api";
import { $ } from "bun";
import { strict as assert } from "node:assert";
import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { createReadStream, existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { toUtf8 } from "./encoding";
import { checkQuality, npiMacro } from "./quality";
import { LAKE_DERIVED } from "./lake-derived";
import { BUILD_DATASETS, DATASETS, RAW, REFRESH_PINS, type Dataset } from "./sources";

const ROOT = resolve(import.meta.dirname, "..");
const DATA = resolve(process.env.PIPELINE_DATA_DIR ?? join(ROOT, ".data"));
const RAW_DIR = join(DATA, "raw");
const PARQUET_DIR = join(DATA, "parquet");

const args = process.argv.slice(2);
const flag = (name: string) => {
  const i = args.indexOf(`--${name}`);
  return i >= 0 ? args[i + 1] : undefined;
};
const snapshot = args.includes("--snapshot");
const only = flag("only")?.split(",");

const log = (table: string, msg: string) =>
  console.log(`${new Date().toISOString().slice(11, 19)} ${table.padEnd(24)} ${msg}`);

// ---------- raw files ----------

const rawFile = (key: string) => join(RAW_DIR, RAW[key].file);

function ensureRaw(key: string) {
  const raw = RAW[key];
  const file = rawFile(key);
  const extracts = raw.extract ? [raw.extract].flat() : [];
  // Files a fetch script derives from its download (flattened API pages) count as targets too.
  const derived = (raw.fetch?.outputs ?? []).map((o) => join(RAW_DIR, o));
  const utf8Copy = raw.utf8Copy ? join(RAW_DIR, raw.utf8Copy) : null;
  const targets = [...extracts.map((e) => join(RAW_DIR, e.to)), ...derived, ...(utf8Copy ? [utf8Copy] : [])];
  const pinMarker = `${file}.source-url`;
  const previousUrl = existsSync(pinMarker) ? readFileSync(pinMarker, "utf8") : undefined;
  const trackedPin = Boolean(REFRESH_PINS[key] || previousUrl);
  if (trackedPin && previousUrl !== raw.url) {
    for (const path of [file, ...targets]) rmSync(path, { force: true });
  }
  if (existsSync(file) && targets.every((t) => existsSync(t))) return;
  for (const t of [file, ...targets]) mkdirSync(dirname(t), { recursive: true });
  // The URL the file came from. After a fallback the marker names the fallback, so the next build tries the pin again.
  let source = raw.url;
  if (raw.fetch) {
    // An API source: the script pages through the API, writes the raw file and derives its outputs.
    // It skips the download when the raw file is already there.
    log(key, `fetching with ${raw.fetch.script}`);
    const r = spawnSync("bun", [join(ROOT, raw.fetch.script)], { stdio: "inherit", env: { ...process.env, PIPELINE_DATA_DIR: DATA } });
    if (r.status !== 0 || !existsSync(file)) throw new Error(`fetch failed: ${raw.fetch.script}`);
  } else if (!existsSync(file)) {
    const curl = (url: string) => spawnSync(
      "curl",
      ["-fsSL", "--retry", "5", "-A", raw.userAgent ?? (url.startsWith("https://data.cms.gov/provider-data/") ? "curl/8" : "Mozilla/5.0 data-pipeline"), "-o", `${file}.part`, url],
      { stdio: "inherit" },
    ).status === 0;
    log(key, `downloading ${raw.url}`);
    if (!curl(raw.url)) {
      if (!raw.fallback) throw new Error(`download failed: ${raw.url}`);
      log(key, `download failed, using the fallback ${raw.fallback}`);
      if (!curl(raw.fallback)) throw new Error(`download failed: ${raw.url} and its fallback ${raw.fallback}`);
      source = raw.fallback;
    }
    renameSync(`${file}.part`, file);
  }
  for (const e of extracts) {
    const target = join(RAW_DIR, e.to);
    if (existsSync(target)) continue;
    log(key, `extracting ${e.member}`);
    // Stream the one member we need; the archives hold PDFs and side files we never read.
    const r = spawnSync("sh", ["-c", 'unzip -pC "$1" "$2" > "$3"', "sh", file, e.member, `${target}.part`], {
      stdio: "inherit",
    });
    if (r.status !== 0) throw new Error(`unzip failed: ${file}`);
    renameSync(`${target}.part`, target);
  }
  if (utf8Copy && !existsSync(utf8Copy)) {
    const { text, encoding } = toUtf8(readFileSync(file));
    log(key, `UTF-8 copy (source is ${encoding})`);
    writeFileSync(`${utf8Copy}.part`, text);
    renameSync(`${utf8Copy}.part`, utf8Copy);
  }
  if (trackedPin) {
    writeFileSync(`${pinMarker}.part`, source);
    renameSync(`${pinMarker}.part`, pinMarker);
  }
}

const parquetPath = (ds: Dataset) => join(PARQUET_DIR, `${ds.table}.parquet`);
const layoutFile = (table: string, name: string) => `${table}_by_${name}.parquet`;
const derivedOf = (table: string) => Object.keys(LAKE_DERIVED).filter((n) => LAKE_DERIVED[n].table === table);

// ---------- transform ----------

const sqlPath = (path) => path.replaceAll("'", "''");

const primaryTaxonomy = () => {
  // NPPES carries up to 15 taxonomy slots; the primary one has its switch set to Y.
  const slots = Array.from({ length: 15 }, (_, i) => i + 1);
  const flagged = slots
    .map((i) => `CASE WHEN "Healthcare Provider Primary Taxonomy Switch_${i}" = 'Y' THEN "Healthcare Provider Taxonomy Code_${i}" END`)
    .join(",\n      ");
  return `coalesce(\n      ${flagged},\n      "Healthcare Provider Taxonomy Code_1")`;
};

function renderSql(ds: Dataset, source = `sql/${ds.table}.sql`) {
  return readFileSync(join(ROOT, "pipeline", source), "utf8")
    .replaceAll("{{raw}}", sqlPath(RAW_DIR))
    .replaceAll("{{raw_files}}", () => ds.raw.map(key => {
      const file = join(RAW_DIR, RAW[key].utf8Copy ?? RAW[key].file);
      const path = !existsSync(file) && existsSync(file + ".zst") ? file + ".zst" : file;
      return `'${path.replaceAll("'", "''")}'`;
    }).join(", "))
    .replaceAll("{{parquet}}", sqlPath(PARQUET_DIR))
    .replaceAll("{{month_1}}", (REFRESH_PINS.reassignment_10?.period ?? "2026-10").slice(0,7) + "-01")
    .replaceAll("{{month_2}}", (REFRESH_PINS.reassignment_11?.period ?? "2026-11").slice(0,7) + "-01")
    .replaceAll("{{month_3}}", (REFRESH_PINS.reassignment?.period ?? "2026-12").slice(0,7) + "-01")
    .replaceAll("{{npi_before}}", REFRESH_PINS.nppes_previous?.period ?? "2026-11-02")
    .replaceAll("{{npi_after}}", REFRESH_PINS.nppes_dec?.period ?? "2026-12-13")
    .replaceAll("{{year}}", String(ds.dataYear))
    .replaceAll("{{released}}", ds.released ?? "")
    .replaceAll("{{primary_taxonomy}}", primaryTaxonomy());
}

/**
 * Write the main Parquet and all declared layout copies as `.part` files first, then rename them
 * into place together so an error building a layout never leaves a new main file paired with a
 * stale layout copy from a previous run.
 */
async function writeParquetWithLayouts(
  duck: DuckDBConnection,
  query: string,
  parquetDir: string,
  table: string,
  layouts: readonly { name: string; sort: string }[] = [],
) {
  mkdirSync(parquetDir, { recursive: true });
  const out = join(parquetDir, `${table}.parquet`);
  await duck.run(`COPY (${query}) TO '${sqlPath(out)}.part' (FORMAT parquet, COMPRESSION zstd, ROW_GROUP_SIZE ${table === "marketplace_providers" ? 1000000 : 100000})`);
  // Same rows, another order (Dataset.layouts). Built from the file just written, so they always match it.
  const builtLayouts: string[] = [];
  for (const l of layouts) {
    const f = join(parquetDir, layoutFile(table, l.name));
    await duck.run(
      `COPY (SELECT * FROM read_parquet('${sqlPath(out)}.part') ORDER BY ${l.sort}) TO '${sqlPath(f)}.part' (FORMAT parquet, COMPRESSION zstd, ROW_GROUP_SIZE 100000)`,
    );
    builtLayouts.push(f);
  }
  // Summaries the server would otherwise compute at boot, from the same rows.
  for (const name of derivedOf(table)) {
    const f = join(parquetDir, `${name}.parquet`);
    await duck.run(`COPY (${LAKE_DERIVED[name].sql(`read_parquet('${sqlPath(out)}.part')`)}) TO '${sqlPath(f)}.part' (FORMAT parquet, COMPRESSION zstd)`);
    builtLayouts.push(f);
  }
  renameSync(`${out}.part`, out);
  for (const f of builtLayouts) renameSync(`${f}.part`, f);
}

async function transform(duck: DuckDBConnection, ds: Dataset) {
  for (const key of ds.raw) if (ds.table !== "marketplace_providers" || !existsSync(rawFile(key) + ".zst")) ensureRaw(key);
  let query = ds.sort ? `SELECT * FROM (${renderSql(ds)}) ORDER BY ${ds.sort}` : renderSql(ds);
  if (ds.table === "marketplace_providers") {
    const dir = mkdtempSync(join(PARQUET_DIR, "listings-"));
    const path = dir.replaceAll("'", "''");
    await duck.run("SET preserve_insertion_order=false");
    const files = ds.raw.filter(k => k.startsWith("qhp_"));
    for (let i = 0; i < files.length; i += 16) {
      const batch = renderSql({ ...ds, raw: files.slice(i, i + 16) }, "marketplace.sql");
      await duck.run(`COPY (${batch}) TO '${path}/raw' (FORMAT parquet, COMPRESSION zstd, PARTITION_BY (band), APPEND)`);
    }
    await duck.run(`CREATE OR REPLACE TEMP TABLE directory_npis AS ${renderSql(ds, "marketplace-registry.sql")}`);
    const parts = [];
    for (const band of readdirSync(join(dir, "raw")).sort()) {
      const file = `'${path}/${band}.parquet'`;
      await duck.run(`COPY (${query.replace("{{band}}", path + "/raw/" + band)}) TO ${file} (FORMAT parquet, COMPRESSION zstd)`);
      parts.push(file);
    }
    await duck.run("RESET preserve_insertion_order");
    query = `SELECT * FROM read_parquet([${parts.join(",")}], hive_partitioning=false)`;
    await writeParquetWithLayouts(duck, query, PARQUET_DIR, ds.table, ds.layouts);
    rmSync(dir, { recursive: true });
  } else await writeParquetWithLayouts(duck, query, PARQUET_DIR, ds.table, ds.layouts);
  return countParquet(duck, ds);
}

async function countParquet(duck: DuckDBConnection, ds: Dataset) {
  const r = await duck.runAndReadAll(`SELECT count(*)::BIGINT AS n FROM read_parquet('${sqlPath(parquetPath(ds))}')`);
  return Number(r.getRowObjects()[0].n);
}


// ---------- published files ----------

const origin = "https://data.openpipe.health";
async function release() {
  const version = flag("release") ?? (await (await fetch(`${origin}/latest.json`)).json()).data_version;
  assert.match(version, /^[a-f0-9]{64}$/);
  const url = `${origin}/releases/${version}`;
  const manifest = await (await fetch(`${url}/manifest.json`)).json();
  assert.equal(manifest.data_version, version);
  await Bun.write(join(DATA, `${version}.json`), JSON.stringify(manifest, null, 2));
  return { url, manifest };
}

async function download(ds: Dataset) {
  const { url, manifest } = published!;
  const files = [`${ds.table}.parquet`, ...(ds.layouts ?? []).map(l => layoutFile(ds.table, l.name)), ...derivedOf(ds.table).map(n => `${n}.parquet`)];
  for (const file of files) {
    const entry = manifest.files.find(f => f.table === ds.table && f.file === file);
    const path = join(PARQUET_DIR, file);
    assert(entry, file);
    await $`curl -fsSL --retry 3 -o ${path + ".part"} ${url + "/" + file}`;
    const hash = createHash("sha256");
    for await (const chunk of createReadStream(path + ".part")) hash.update(chunk);
    assert.equal(hash.digest("hex"), entry.sha256, file);
    renameSync(path + ".part", path);
  }
}

// ---------- local warehouse ----------

const wanted = new Set(only ?? DATASETS.map(d => d.table));
if (only) {
  const unknown = only.filter(t => !DATASETS.some(d => d.table === t));
  if (unknown.length) throw new Error(`unknown dataset(s): ${unknown.join(", ")}`);
}
if (!snapshot) {
  for (const ds of [...DATASETS].reverse()) {
    if (wanted.has(ds.table)) for (const table of ds.after ?? []) wanted.add(table);
  }
}
let selected = (snapshot ? DATASETS : BUILD_DATASETS).filter(ds => wanted.has(ds.table));
const useRelease = (ds: Dataset) => snapshot || (ds.raw.includes("irs990_hospitals") && !process.env.PHILANTHROPIA_HOSPITALS);
mkdirSync(PARQUET_DIR, { recursive: true });
const published = selected.some(useRelease) ? await release() : null;
if (snapshot && !only) selected = selected.filter(ds => published!.manifest.files.some(f => f.file === `${ds.table}.parquet`));
const warehouse = join(DATA, "openpipe.duckdb");
const instance = await DuckDBInstance.create(warehouse, {
  threads: process.env.PIPELINE_THREADS ?? "4",
  memory_limit: process.env.PIPELINE_MEMORY ?? "8GB",
  temp_directory: join(DATA, "duckdb-tmp"),
});
const duck = await instance.connect();
await duck.run(npiMacro);
for (const ds of selected) {
  if (useRelease(ds)) {
    await download(ds);
    log(ds.table, "verified published Parquet");
  } else {
    const rows = await transform(duck, ds);
    log(ds.table, `built ${rows.toLocaleString()} rows`);
  }
  const source = useRelease(ds)
    ? published!.manifest.files.find(f => f.file === `${ds.table}.parquet`).source_release
    : { publisher: ds.publisher, url: ds.url, version: ds.version, data_year: ds.dataYear };
  await duck.run(`CREATE OR REPLACE VIEW "${ds.table}" AS SELECT * FROM read_parquet('${sqlPath(parquetPath(ds))}')`);
  await duck.run(`COMMENT ON VIEW "${ds.table}" IS '${sqlPath(JSON.stringify(source))}'`);
}
duck.closeSync();
instance.closeSync();
if (!snapshot) await checkQuality(PARQUET_DIR, selected.map(ds => ds.table));
console.log(`Loaded ${selected.length} table(s) in ${warehouse}`);
