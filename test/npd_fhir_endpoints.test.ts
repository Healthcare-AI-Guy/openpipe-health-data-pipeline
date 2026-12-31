/** Runs the real pipeline/sql/npd_fhir_endpoints.sql against a small synthetic fixture. No network needed. */
import { expect, test } from "bun:test";
import { DuckDBInstance } from "@duckdb/node-api";
import { mkdirSync, mkdtempSync, readFileSync, rmSync } from "node:fs";
import { join, resolve } from "node:path";

const root = resolve(import.meta.dir, "..");

test("matches developers to endpoints regardless of a trailing slash", async () => {
  mkdirSync(join(root, ".data"), { recursive: true });
  const dir = mkdtempSync(join(root, ".data", "fixture-"));
  const instance = await DuckDBInstance.create(":memory:");
  const db = await instance.connect();
  try {
    mkdirSync(join(dir, "npd"));
    await db.run(`COPY (SELECT * FROM (VALUES
        ('https://slash-in-lantern.example.org/r4/', 'Epic'),
        ('https://slash-in-directory.example.org/r4', 'Epic'),
        ('https://exact.example.org/r4/', 'Epic'),
        ('https://two-developers.example.org/r4', 'Epic')
      ) t(endpoint, developer)) TO '${dir}/practice_ehr.parquet' (FORMAT parquet)`);
    await db.run(`COPY (SELECT * FROM (VALUES
        ('CHPL', 'https://from-endpoint-list.example.org/r4/', 'athenahealth'),
        ('CHPL', 'https://two-developers.example.org/r4/', 'athenahealth')
      ) t(source, url, api_developer_name)) TO '${dir}/lantern_ep.csv' (HEADER)`);
    await db.run(`COPY (SELECT id, 'active' AS status, 'n' AS name, {'code': 'hl7-fhir-rest'} AS "connectionType",
        address, {'reference': 'Organization/1'} AS "managingOrganization"
      FROM (VALUES
        ('1', 'https://slash-in-lantern.example.org/r4'),
        ('2', 'https://slash-in-directory.example.org/r4/'),
        ('3', 'https://exact.example.org/r4/'),
        ('4', 'https://from-endpoint-list.example.org/r4'),
        ('5', 'https://two-developers.example.org/r4'),
        ('6', 'https://exact.example.org/r4/other')
      ) t(id, address)) TO '${dir}/npd/03-Endpoint.ndjson.zst' (FORMAT json, COMPRESSION zstd)`);

    const sql = readFileSync(join(root, "pipeline/sql/npd_fhir_endpoints.sql"), "utf8")
      .replaceAll("{{parquet}}", dir).replaceAll("{{raw}}", dir);
    const rows = (await db.runAndReadAll(`SELECT endpoint_id, endpoint, developer FROM (${sql}) ORDER BY endpoint_id`)).getRows();
    expect(rows).toEqual([
      ["1", "https://slash-in-lantern.example.org/r4", "Epic"],
      ["2", "https://slash-in-directory.example.org/r4/", "Epic"],
      ["3", "https://exact.example.org/r4/", "Epic"],
      ["4", "https://from-endpoint-list.example.org/r4", "athenahealth"],
      ["5", "https://two-developers.example.org/r4", null], // listed under two developers, so left unnamed
      ["6", "https://exact.example.org/r4/other", null], // a different path is a different endpoint
    ]);
  } finally {
    db.closeSync();
    instance.closeSync();
    rmSync(dir, { recursive: true });
  }
});
