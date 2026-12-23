/**
 * The certified products behind each hospital's Promoting Interoperability attestation, one program year ahead of ONC.
 * CMS publishes the hospital's certification ID as soon as a year closes; ONC's decoded file follows many months later.
 * This decodes the IDs itself with ONC's Certified Health IT Product List (CHPL).
 *
 *   raw/pi_hospital.csv           the CMS file as published (one program year)
 *   raw/pi_hospital/products.csv  ccn, year, cehrt_id, chpl_id, developer, product, for every year seen so far
 *
 * CHPL needs a free key (chpl.healthit.gov, CHPL API) in CHPL_API_KEY and allows one request per 2 seconds, so each ID is
 * looked up once and kept in CEHRT_DIR (never emptied with the raw files). The first run takes about half an hour.
 */
import { DuckDBInstance } from "@duckdb/node-api";
import { execFileSync } from "node:child_process";
import { copyFileSync, existsSync, mkdirSync, readFileSync, renameSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { RAW } from "../sources";

type Product = { chplProductNumber: string; vendor: string; name: string };
const data = process.env.PIPELINE_DATA_DIR ?? ".data";
const csv = join(data, "raw/pi_hospital.csv");
const out = join(data, "raw/pi_hospital/products.csv");
const kept = process.env.CEHRT_DIR ?? join(data, "inputs/cehrt");
for (const dir of [dirname(out), kept]) mkdirSync(dir, { recursive: true });
if (!existsSync(csv)) {
  execFileSync("curl", ["-fsSL", "--retry", "5", "-A", "curl/8", "-o", `${csv}.part`, RAW.pi_hospital.url]);
  renameSync(`${csv}.part`, csv);
}

const db = await (await DuckDBInstance.create(":memory:")).connect();
const rows = async (sql: string) => (await db.runAndReadAll(sql)).getRowObjects() as Record<string, string>[];
const attested = await rows(`SELECT DISTINCT right("End Date", 4) AS year FROM read_csv('${csv}', header = true, all_varchar = true)`);
if (attested.length !== 1 || !/^20\d\d$/.test(attested[0].year)) throw new Error("Expected one program year in the CMS Promoting Interoperability file");
copyFileSync(csv, join(kept, `attested_${attested[0].year}.csv`));
await db.run(`CREATE TABLE ids AS SELECT upper(lpad(trim("Facility ID"), 6, '0')) AS ccn, right("End Date", 4) AS year, upper(trim("CEHRT ID")) AS cehrt_id
  FROM read_csv('${join(kept, "attested_*.csv")}', header = true, all_varchar = true) WHERE regexp_full_match(upper(trim("CEHRT ID")), '[0-9A-Z]{15}')`);

const cache = join(kept, "products.json");
const known: Record<string, Product[]> = existsSync(cache) ? JSON.parse(readFileSync(cache, "utf8")) : {};
const save = () => { writeFileSync(`${cache}.part`, JSON.stringify(known)); renameSync(`${cache}.part`, cache); };
const missing = (await rows("SELECT DISTINCT cehrt_id FROM ids ORDER BY 1")).map((r) => r.cehrt_id).filter((id) => !known[id]);
if (missing.length && !process.env.CHPL_API_KEY) throw new Error(`${missing.length} certification IDs need decoding: set CHPL_API_KEY (free, https://chpl.healthit.gov)`);
let unknown = 0;
for (const [i, id] of missing.entries()) {
  for (let attempt = 1; ; attempt++) {
    await Bun.sleep(2100);
    const res = await fetch(`https://chpl.healthit.gov/rest/certification_ids/${encodeURIComponent(id)}`, {
      headers: { "API-Key": process.env.CHPL_API_KEY! }, signal: AbortSignal.timeout(60_000),
    }).catch(() => undefined);
    if (res?.ok) {
      known[id] = ((await res.json()) as { products: Product[] }).products.map(({ chplProductNumber, vendor, name }) => ({ chplProductNumber, vendor, name }));
      break;
    }
    if (res?.status === 404) { unknown++; break; } // mistyped by the hospital
    if (attempt === 5) { save(); throw new Error(`CHPL lookup failed (${res?.status ?? "no answer"})`); }
  }
  if (i % 50 === 49) save();
}
save();
const total = Object.keys(known).length + unknown;
if (unknown > total / 10) throw new Error(`CHPL does not know ${unknown} of ${total} certification IDs`);
writeFileSync(join(data, "raw/pi_hospital/known.json"), JSON.stringify(Object.entries(known).flatMap(([cehrt_id, list]) => list.map((p) => ({ cehrt_id, ...p })))));
await db.run(`COPY (SELECT DISTINCT i.ccn, i.year, i.cehrt_id, k."chplProductNumber" AS chpl_id, k.vendor AS developer, k.name AS product
  FROM ids i JOIN read_json('${join(data, "raw/pi_hospital/known.json")}') k USING (cehrt_id) ORDER BY ALL) TO '${out}.part' (HEADER)`);
renameSync(`${out}.part`, out);
console.log(`Hospital certification IDs: ${Object.keys(known).length} decoded, ${missing.length - unknown} new, ${unknown} unknown to CHPL`);
