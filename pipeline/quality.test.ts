import { expect, test } from "bun:test";
import { DuckDBInstance } from "@duckdb/node-api";
import { readdirSync } from "node:fs";
import { npiColumns, npiMacro } from "./quality";
import { relationships } from "./relationships";
import tables from "./schema.json";
import { BUILD_DATASETS } from "./sources";

test("every table has SQL, a schema and all its inputs available in build order", () => {
  const names = BUILD_DATASETS.map(d => d.table);
  expect(names.toSorted()).toEqual(tables.map(t => t.name).sort());
  expect(names.map(n => n + ".sql").sort()).toEqual(readdirSync("pipeline/sql").filter(f => f.endsWith(".sql")).sort());
  for (const d of BUILD_DATASETS) {
    for (const input of d.after ?? []) expect(names.slice(0, names.indexOf(d.table))).toContain(input);
  }
});

test("every join refers to columns in the published schema", () => {
  const columns = new Map(tables.map(t => [t.name, Object.keys(t.columns)]));
  for (const r of relationships) {
    expect(r.fields.length).toBe(r.columns.length);
    for (const field of r.fields) expect(columns.get(r.child)).toContain(field);
    for (const field of r.columns) expect(columns.get(r.parent)).toContain(field);
  }
});

test("every NPI column in the schema is validated", () => {
  for (const t of tables) for (const name of Object.keys(t.columns)) {
    if (name === "npi" || name.endsWith("_npi")) expect(npiColumns).toContain(name);
  }
});

test("NPI validation rejects incorrect check digits, prefixes and lengths", async () => {
  const db = await DuckDBInstance.create(":memory:");
  const conn = await db.connect();
  await conn.run(npiMacro);
  const result = await conn.runAndReadAll("SELECT valid_npi(1234567893), valid_npi(1234567890), valid_npi(3234567899), valid_npi(123), valid_npi(NULL::BIGINT)");
  expect(result.getRows()).toEqual([[true, false, false, false, null]]);
  conn.closeSync();
  db.closeSync();
});
