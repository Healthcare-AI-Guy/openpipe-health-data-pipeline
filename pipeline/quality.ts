import { DuckDBInstance } from "@duckdb/node-api";
import { strict as assert } from "node:assert";
import { join, resolve } from "node:path";
import tables from "./schema.json";
import { relationships } from "./relationships";

const schema = tables.map(t => ({ ...t, columns: Object.entries(t.columns).map(([name, type]) => ({ name, type, nullable: !t.required.includes(name) })) }));
const naturalKeys = new Map([["ma_plans", ["contract_id", "plan_id"]], ["rollup_medicaid_drug_state", ["state", "year", "brand_name", "generic_name"]]]);
const required = new Set([
  "ma_enrollment_county.ma_plans", "medicare_service.medicare_provider", "partd_drug.partd_provider",
  "dme_supplier_services.dme_suppliers", "dme_referrer_services.dme_referrers", "provider_wrvus.medicare_provider",
  "group_members.groups", "trial_sites.trials", "trial_investigators.trials", "aco_participants.acos",
  "hospital_owners.hospitals", "facility_owners.facilities", "medicare_service.hcpcs",
]);

export async function checkQuality(dir = resolve(process.env.PIPELINE_DATA_DIR ?? ".data", "parquet"), only = schema.map(t => t.name)) {
  const instance = await DuckDBInstance.create(":memory:", { threads: "4", memory_limit: "4GB" });
  const db = await instance.connect();
  const rows = async (sql = "") => (await db.runAndReadAll(sql)).getRowObjects();
  const tables = [];
  const lookups = [];
  try {
    for (const t of schema.filter(t => only.includes(t.name))) {
      const table = t.name;
      const key = t.primaryKey.length ? t.primaryKey : naturalKeys.get(table);
      assert(key, "Missing row key for " + table);
      const file = join(dir, table + ".parquet").replaceAll("'", "''");
      await db.run(`CREATE VIEW "${table}" AS FROM read_parquet('${file}')`);
      const types = new Map((await rows(`DESCRIBE "${table}"`)).map(c => [c.column_name, c.column_type]));
      assert.equal(types.size, t.columns.length, table + " column count");
      const stats = ["count(*) AS total"];
      const invalid = [];
      for (const col of t.columns) {
        const name = col.name;
        const field = `"${name}"`;
        const width = col.type.match(/^char\((\d+)\)$/);
        const type = width || col.type === "text" ? "VARCHAR" : col.type === "double precision" ? "DOUBLE" : col.type.toUpperCase();
        if (type === "INTEGER" && name === "id" && types.get(name) === "BIGINT") invalid.push(`try_cast(${field} AS INTEGER) IS NULL`);
        else assert.equal(types.get(name), type, table + "." + name);
        stats.push(`count(*) - count(${field}) AS "null_${name}"`);
        if (!col.nullable || t.primaryKey.includes(name) || (key.includes(name) && !["plan_id", "generic_name"].includes(name))) invalid.push(`${field} IS NULL`);
        if (width) invalid.push(`length(${field}) <> ${width[1]}`);
        if (name === "zip5") invalid.push(`NOT regexp_full_match(${field}, '[0-9]{5}')`);
        if (type === "DOUBLE") invalid.push(`NOT isfinite(${field})`);
        if (type === "VARCHAR") invalid.push(`${field} = ''`);
        if (["npi", "buyer_npi", "seller_npi"].includes(name)) {
          const digits = Array.from({length: 10}, (_, i) => `((${field} // ${10 ** i}) % 10)`);
          const sum = digits.map((d, i) => i % 2 ? `(2 * ${d} - if(${d} > 4, 9, 0))` : d).join(" + ");
          stats.push(`countif(${field} NOT BETWEEN 1000000000 AND 2999999999 OR (24 + ${sum}) % 10 <> 0) AS invalid_${name}`);
        }
      }
      if (table === "fda_device_registrations") {
        stats.push("countif(country_code = 'US') AS us_rows");
        invalid.push("country_code = 'US' AND zip5 IS NULL");
      }
      const [s] = await rows(`SELECT ${stats.join(", ")}, countif(${invalid.join(" OR ")}) AS invalid FROM "${table}"`);
      assert(Number(s.total) > 0 && !s.invalid, `${table} has ${s.total} rows and ${s.invalid} invalid records`);
      if (table === "fda_device_registrations") assert(s.us_rows, "Missing US device listings");
      if (table === "providers") assert(!s.invalid_npi, "Invalid registry NPI");
      const duplicate = await rows(`SELECT 1 FROM "${table}" GROUP BY ${key.join(", ")} HAVING count(*) > 1 LIMIT 1`);
      assert(!duplicate.length, `Duplicate ${table} key (${key.join(", ")})`);
      tables.push({ table, key, ...Object.fromEntries(Object.entries(s).map(([k, v]) => [k, Number(v)])) });
    }
    for (const r of relationships) {
      const {child, parent, fields, columns, scope, on} = r;
      if (!only.includes(child) || !only.includes(parent)) continue;
      const name = child + "." + parent;
      assert.deepEqual(columns, tables.find(t => t.table === parent)?.key, "Incomplete parent key on " + on);
      const complete = fields.map(k => `${child}.${k} IS NOT NULL`).join(" AND ");
      const [s] = await rows(`SELECT count(*) AS total, countif(${complete}) AS populated, count(${parent}.${columns[0]}) AS matches
        FROM "${child}" LEFT JOIN "${parent}" ON ${on} WHERE ${scope || "true"}`);
      const [base] = await rows(`SELECT count(*) AS n FROM "${child}" WHERE ${scope || "true"}`);
      assert.equal(s.total, base.n, "Row multiplication on " + on);
      if (s.populated) assert(s.matches, "No matching keys on " + on);
      const unmatched = Number(s.populated) - Number(s.matches);
      if (required.has(name)) assert.equal(s.matches, base.n, "Missing parent on " + on);
      lookups.push({ child, parent, on, required: required.has(name), rows: Number(base.n), populated: Number(s.populated), matched: Number(s.matches), unmatched });
    }
    if (only.includes("ma_enrollment_county") && only.includes("ma_plans")) {
      const mismatches = await rows(`SELECT 1 FROM ma_plans p LEFT JOIN (
        SELECT contract_id, plan_id, sum(enrollment) AS n, count(enrollment) AS reported, count(*) - count(enrollment) AS suppressed
        FROM ma_enrollment_county GROUP BY ALL
      ) e USING (contract_id, plan_id) WHERE p.enrollment IS DISTINCT FROM e.n
        OR p.counties IS DISTINCT FROM coalesce(e.reported, 0) OR p.suppressed_counties IS DISTINCT FROM coalesce(e.suppressed, 0) LIMIT 1`);
      assert(!mismatches.length, "Plan totals or suppressed counts differ from county enrollment");
    }
    const report = JSON.stringify({ tables, lookups }, null, 2);
    await Bun.write(join(dir, "quality.json"), report);
    console.log(`Checked ${tables.length} tables and ${lookups.length} relationships in ${dir}/quality.json`);
    return report;
  } finally {
    db.closeSync();
    instance.closeSync();
  }
}

if (import.meta.main) await checkQuality();
