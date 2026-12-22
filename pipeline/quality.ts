import { DuckDBInstance } from "@duckdb/node-api";
import { strict as assert } from "node:assert";
import { join, resolve } from "node:path";
import tables from "./schema.json";
import { relationships } from "./relationships";

const schema = tables.map(t => ({ ...t, columns: Object.entries(t.columns).map(([name, type]) => ({ name, type, nullable: !t.required.includes(name) })) }));
const naturalKeys = new Map([["ma_plans", ["contract_id", "plan_id"]], ["rollup_medicaid_drug_state", ["state", "year", "brand_name", "generic_name"]]]);
const required = new Set([
  "npd_affiliations.npd_organizations", "npd_practices.npd_organizations", "npd_network_members.npd_organizations", "npd_plans.npd_organizations",
  "npd_service_locations.npd_locations", "npd_service_networks.npd_organizations", "npd_plan_networks.npd_organizations",
  "facility_addresses.facility_enrollments", "facility_npi_links.facility_enrollments", "facility_npi_links.hospitals", "facility_npi_links.facilities",
  "npd_network_members.npd_providers", "npd_affiliations.npd_providers", "npd_practices.npd_providers", "npd_fhir_links.npd_providers",
  "npd_fhir_links.npd_fhir_endpoints", "npd_service_networks.npd_services", "npd_service_locations.npd_services", "npd_plan_networks.npd_plans",
  "marketplace_plans.marketplace_networks", "marketplace_network_members.marketplace_networks",
  "pubmed_coauthors.providers", "marketplace_providers.marketplace_plans", "benefit_advisers.employer_health_plans", "hospital_rates.hospitals",
  "covered_entity_npis.covered_entities", "practice_labs.groups", "practice_labs.clinical_labs", "provider_changes.providers",
  "providers.npi_registry", "nppes_locations.npi_registry", "organization_aliases.npi_registry", "provider_endpoints.npi_registry", "provider_endpoint_domains.npi_registry",
  "medicare_provider.provider_history", "medicare_service.provider_history", "partd_provider.provider_history", "partd_drug.provider_history",
  "dme_referrers.provider_history", "dme_referrer_services.provider_history", "dme_suppliers.provider_history", "dme_supplier_services.provider_history",
  "dme_referrer_services.dme_hcpcs", "dme_supplier_services.dme_hcpcs",
  "hospital_990_people.hospital_990", "hospital_990_people.hospital_990_filings", "hospital_990.hospital_990_filings",
  "ma_enrollment_county.ma_plans", "medicare_service.medicare_provider", "partd_drug.partd_provider",
  "dme_supplier_services.dme_suppliers", "dme_referrer_services.dme_referrers", "provider_wrvus.medicare_provider",
  "group_members.groups", "trial_sites.trials", "trial_investigators.trials", "aco_participants.acos",
  "hospital_owners.hospitals", "facility_owners.facilities", "medicare_service.hcpcs",
]);

const digits = Array.from({length: 10}, (_, i) => `((n // ${10 ** i}) % 10)`);
const sum = digits.map((d, i) => i % 2 ? `(2 * ${d} - if(${d} > 4, 9, 0))` : d).join(" + ");
export const npiMacro = `CREATE TEMP MACRO valid_npi(n) AS (n BETWEEN 1000000000 AND 2999999999 AND (24 + ${sum}) % 10 = 0)`;
// Columns that must hold a valid NPI wherever they are set: one invalid value fails the table.
export const npiColumns = ["npi", "buyer_npi", "seller_npi", "coauthor_npi", "billing_npi", "prescriber_npi", "pi_npi"];

export async function checkQuality(dir = resolve(process.env.PIPELINE_DATA_DIR ?? ".data", "parquet"), only = schema.map(t => t.name)) {
  const instance = await DuckDBInstance.create(":memory:", { threads: "4", memory_limit: "4GB" });
  const db = await instance.connect();
  const rows = async (sql = "") => (await db.runAndReadAll(sql)).getRowObjects();
  const tables = [];
  const lookups = [];
  try {
    await db.run(npiMacro);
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
        if (npiColumns.includes(name)) {
          stats.push(`countif(NOT valid_npi(${field})) AS invalid_${name}`);
        }
      }
      if (table === "signals") invalid.push("entity_type IN ('clinician','organization') AND valid_npi(try_cast(entity_id AS BIGINT)) IS NOT TRUE");
      if (table === "npi_registry") invalid.push("status NOT IN ('active','deactivated') OR (status = 'active') <> (entity_type IS NOT NULL) OR (status = 'deactivated' AND deactivation_date IS NULL) OR reactivation_date < deactivation_date");
      if (table === "provider_history") {
        const names = "medicare_name, partd_name, dme_referrer_name, dme_supplier_name";
        invalid.push(`coalesce(${names}) IS NULL OR entity_type NOT IN ('I','O') OR name_conflict <> (least(${names}) <> greatest(${names}))`);
        stats.push("countif(name_conflict) AS name_conflicts");
      }
      if (table === "dme_hcpcs") invalid.push("NOT regexp_full_match(hcpcs_code, '[A-Z][0-9]{4}') OR year(added_date) > year OR year(termination_date) < year OR termination_date < added_date");
      if (table === "organization_aliases") invalid.push("name_type NOT IN ('3','4','5')");
      if (table === "provider_endpoints" || table === "nppes_locations") {
        invalid.push("source_rows < 1");
        stats.push("sum(source_rows) AS source_rows");
        if (table === "provider_endpoints") stats.push("countif(NOT format_matches) AS format_mismatches");
      }
      if (table === "hospital_990_filings") {
        invalid.push("form NOT IN ('990','990EZ') OR (has_schedule_h AND form <> '990')");
        stats.push("count(distinct object_id) AS filings", "countif(has_schedule_h) AS schedule_h");
      }
      if (table === "fda_device_registrations") {
        stats.push("countif(country_code = 'US') AS us_rows");
        invalid.push("country_code = 'US' AND zip5 IS NULL");
      }
      const [s] = await rows(`SELECT ${stats.join(", ")}, countif(${invalid.join(" OR ")}) AS invalid FROM "${table}"`);
      assert(Number(s.total) > 0 && !s.invalid, `${table} has ${s.total} rows and ${s.invalid} invalid records`);
      if (table === "hospital_990_filings") assert.equal(s.filings, s.total, "Duplicate IRS return");
      if (table === "fda_device_registrations") assert(s.us_rows, "Missing US device listings");
      for (const field of npiColumns) assert(!s["invalid_" + field], `Invalid ${table}.${field}`);
      const ranges = table === "marketplace_providers" || table === "marketplace_network_members"
        ? (await rows(`SELECT DISTINCT npi // 50000000 AS bucket FROM "${table}"`)).map(r => ` WHERE npi >= ${r.bucket} * 50000000::BIGINT AND npi < (${r.bucket} + 1) * 50000000::BIGINT`)
        : [""];
      for (const range of ranges) {
        const duplicate = await rows(`SELECT 1 FROM "${table}"${range} GROUP BY ${key.join(", ")} HAVING count(*) > 1 LIMIT 1`);
        assert(!duplicate.length, `Duplicate ${table} key (${key.join(", ")})`);
      }
      tables.push({ table, key, ...Object.fromEntries(Object.entries(s).map(([k, v]) => [k, Number(v)])) });
    }
    for (const r of relationships) {
      const {child, parent, fields, columns, scope, on} = r;
      if (!only.includes(child) || !only.includes(parent)) continue;
      const name = child + "." + parent;
      assert.deepEqual(columns, tables.find(t => t.table === parent)?.key, "Incomplete parent key on " + on);
      const complete = fields.map(k => `${child}.${k} IS NOT NULL`).join(" AND ");
      const identity = parent === "provider_history" && ["medicare", "partd", "dme_referrer", "dme_supplier"].find(prefix => child.startsWith(prefix));
      const [s] = await rows(`SELECT count(*) AS total, countif(${complete}) AS populated, count(${parent}.${columns[0]}) AS matches
        ${identity ? ", count(provider_history." + identity + "_name) AS names" : ""}
        FROM "${child}" LEFT JOIN "${parent}" ON ${on} WHERE ${scope || "true"}`);
      const [base] = await rows(`SELECT count(*) AS n FROM "${child}" WHERE ${scope || "true"}`);
      assert.equal(s.total, base.n, "Row multiplication on " + on);
      if (identity) assert.equal(s.names, base.n, "Missing historical name for " + child);
      if (s.populated) assert(s.matches, "No matching keys on " + on);
      const unmatched = Number(s.populated) - Number(s.matches);
      if (required.has(name)) assert.equal(s.matches, base.n, "Missing parent on " + on);
      lookups.push({ child, parent, on, required: required.has(name), rows: Number(base.n), populated: Number(s.populated), matched: Number(s.matches), unmatched });
    }
    if (only.includes("npi_registry") && only.includes("providers")) {
      const mismatch = await rows(`SELECT 1 FROM (SELECT * FROM npi_registry WHERE status = 'active') r FULL JOIN providers p USING (npi)
        WHERE p.entity_type IS DISTINCT FROM r.entity_type OR p.enumeration_date IS DISTINCT FROM r.enumeration_date LIMIT 1`);
      assert(!mismatch.length, "Active registry differs from providers");
    }
    if (only.includes("hospitals") && only.includes("hospital_owners")) {
      const mismatch = await rows(`SELECT h.ccn FROM hospitals h LEFT JOIN (
        SELECT ccn, count(*) AS n, bool_or(is_private_equity) AS pe,
          arg_max(owner_name, pct_ownership ORDER BY id) FILTER (WHERE pct_ownership > 0) AS top_owner
        FROM hospital_owners GROUP BY ccn
      ) o USING (ccn) WHERE h.owner_count IS DISTINCT FROM o.n OR h.has_private_equity_owner IS DISTINCT FROM o.pe
        OR h.top_owner IS DISTINCT FROM o.top_owner LIMIT 1`);
      assert(!mismatch.length, "Hospital ownership summary disagrees with disclosures");
    }
    if (only.includes("hospital_990_filings") && only.includes("hospital_990")) {
      const mismatch = await rows(`SELECT 1 FROM hospital_990_filings f LEFT JOIN hospital_990 h USING (ein, tax_year)
        WHERE h.ein IS NULL OR (NOT has_schedule_h AND (community_benefit_net IS NOT NULL OR charity_care_net IS NOT NULL OR has_written_fap IS NOT NULL)) LIMIT 1`);
      assert(!mismatch.length, "Incorrect filing or Schedule H attribution");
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
