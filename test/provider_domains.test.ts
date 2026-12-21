/**
 * Runs the real pipeline/sql/provider_domains.sql against the published release Parquet.
 * Inputs are cached in .data/test-cache/<data_version>/ (gitignored); the first run of each release
 * needs the network. Cases the published data cannot isolate run against a small synthetic fixture.
 */
import { afterAll, beforeAll, expect, test } from "bun:test";
import { DuckDBInstance, type DuckDBConnection } from "@duckdb/node-api";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, renameSync, rmSync } from "node:fs";
import { join, resolve } from "node:path";

const root = resolve(import.meta.dir, "..");
const origin = "https://data.openpipe.health";

let instance: DuckDBInstance;
let db: DuckDBConnection;

const one = async (sql: string) => (await db.runAndReadAll(sql)).getRows()[0][0];
const count = async (from: string) => Number(await one(`SELECT count(*) FROM ${from}`));
const tableSql = (parquet: string) =>
  readFileSync(join(root, "pipeline", "sql", "provider_domains.sql"), "utf8").replaceAll("{{parquet}}", parquet);

beforeAll(async () => {
  const { data_version } = await (await fetch(`${origin}/latest.json`)).json();
  const cache = join(root, ".data", "test-cache", data_version);
  mkdirSync(cache, { recursive: true });
  const base = `${origin}/releases/${data_version}`;
  instance = await DuckDBInstance.create(":memory:", { threads: "4", memory_limit: "4GB" });
  db = await instance.connect();

  const endpoints = join(cache, "provider_endpoints.parquet");
  if (!existsSync(endpoints)) {
    await Bun.$`curl -fsSL --retry 3 -o ${endpoints + ".part"} ${base + "/provider_endpoints.parquet"}`;
    renameSync(endpoints + ".part", endpoints);
  }
  // providers.parquet is hundreds of MB and the SQL reads two columns, so cache only those.
  const providers = join(cache, "providers.parquet");
  if (!existsSync(providers)) {
    await db.run("INSTALL httpfs; LOAD httpfs;");
    await db.run(`COPY (SELECT npi, entity_type FROM read_parquet('${base}/providers.parquet')) TO '${providers}.part' (FORMAT parquet)`);
    renameSync(providers + ".part", providers);
  }

  await db.run(`CREATE TABLE pd AS SELECT * FROM (${tableSql(cache)})`);
}, 600_000);

afterAll(() => {
  db?.closeSync();
  instance?.closeSync();
});

test("has the published columns and types", async () => {
  const rows = (await db.runAndReadAll("DESCRIBE pd")).getRows();
  expect(rows.map(r => [r[0], r[1]])).toEqual([
    ["npi", "BIGINT"],
    ["registrable_domain", "VARCHAR"],
    ["entity_type", "VARCHAR"],
    ["endpoint_types", "VARCHAR"],
    ["npi_count", "INTEGER"],
    ["shared_domain", "BOOLEAN"],
    ["is_known_vendor", "BOOLEAN"],
  ]);
});

test("reduces to registrable domain", async () => {
  expect(await count("pd WHERE len(str_split(registrable_domain, '.')) <> 2")).toBe(0);
  expect(await count("pd WHERE registrable_domain = 'kp.org'")).toBeGreaterThan(0);
  expect(await count("pd WHERE registrable_domain = 'careepicwest.kp.org'")).toBe(0);
});

test("normalises case and trailing dot", async () => {
  expect(await count("pd WHERE registrable_domain <> lower(registrable_domain) OR registrable_domain LIKE '%.'")).toBe(0);
});

test("excludes unusable endpoints", async () => {
  expect(await count(`pd WHERE registrable_domain IS NULL
    OR registrable_domain NOT LIKE '%.%'
    OR regexp_full_match(registrable_domain, '[0-9.]+')
    OR registrable_domain IN ('localhost')
    OR NOT regexp_full_match(registrable_domain, '[\\p{L}\\p{N}_-]+[.][\\p{L}\\p{N}_-]+')`)).toBe(0); // typos such as "kp,org"
});

test("grain is unique per (npi, domain) with sorted distinct endpoint types", async () => {
  expect(await count("(SELECT npi, registrable_domain FROM pd GROUP BY 1, 2 HAVING count(*) > 1)")).toBe(0);
  expect(await count("pd WHERE endpoint_types LIKE '%,%'")).toBeGreaterThan(0);
  expect(await count(`pd WHERE endpoint_types <> array_to_string(list_sort(list_distinct(str_split(endpoint_types, ','))), ',')
    OR endpoint_types LIKE '% %'`)).toBe(0);
});

test("shared_domain matches npi_count", async () => {
  expect(await count("pd WHERE shared_domain <> (npi_count >= 50) OR shared_domain IS NULL")).toBe(0);
  expect(await count(`(SELECT registrable_domain FROM pd GROUP BY 1
    HAVING count(DISTINCT npi_count) > 1 OR min(npi_count) <> count(DISTINCT npi))`)).toBe(0);
});

test("flags vendor domains only", async () => {
  for (const [domain, vendor] of [["epichosted.com", true], ["athenahealth.com", true], ["cerner.com", true], ["kp.org", false], ["vumc.org", false]] as const) {
    expect(await count(`pd WHERE registrable_domain = '${domain}'`)).toBeGreaterThan(0);
    expect(await count(`pd WHERE registrable_domain = '${domain}' AND is_known_vendor IS DISTINCT FROM ${vendor}`)).toBe(0);
  }
});

test("fixture: bare hosts, URLs with '@', format_matches and NPIs absent from providers", async () => {
  mkdirSync(join(root, ".data"), { recursive: true });
  const dir = mkdtempSync(join(root, ".data", "fixture-"));
  try {
    await db.run(`COPY (SELECT * FROM (VALUES
      (1::BIGINT, 'REST', 'FHIR.Example.org/r4', true),
      (1, 'SOAP', 'soap.example.org:8443/x', true),
      (2, 'FHIR', 'https://sendsafe.to/someone@gmail.com', true),
      (3, 'DIRECT', 'a@rejected-format.org', false),
      (4, 'DIRECT', 'b@direct.not-in-providers.org', true),
      (5, 'REST', 'localhost:8080/x', true),
      (6, 'REST', '10.0.0.1/x', true),
      (7, 'REST', 'https://user@host.example.org/x', true),
      -- With a password the host is lost unless userinfo is stripped: the ':' ends the host match.
      (8, 'REST', 'https://user:secret@host.example.net/x', true)
    ) t(npi, endpoint_type, endpoint, format_matches)) TO '${dir}/provider_endpoints.parquet' (FORMAT parquet)`);
    await db.run(`COPY (SELECT * FROM (VALUES (1::BIGINT, 'O'), (2, 'I'), (3, 'O')) t(npi, entity_type))
      TO '${dir}/providers.parquet' (FORMAT parquet)`);
    const rows = (await db.runAndReadAll(
      `SELECT npi::INTEGER, registrable_domain, entity_type, endpoint_types FROM (${tableSql(dir)}) ORDER BY npi`,
    )).getRows();
    expect(rows).toEqual([
      [1, "example.org", "O", "REST,SOAP"],
      [2, "sendsafe.to", "I", "FHIR"],
      [4, "not-in-providers.org", null, "DIRECT"],
      [7, "example.org", null, "REST"],
      [8, "example.net", null, "REST"],
    ]);
  } finally {
    rmSync(dir, { recursive: true });
  }
});
