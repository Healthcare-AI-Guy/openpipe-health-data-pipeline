import { DuckDBInstance } from "@duckdb/node-api";
import { copyFileSync, existsSync, mkdirSync } from "node:fs";
import { join, resolve } from "node:path";

const DATA = process.env.PIPELINE_DATA_DIR ?? join(resolve(import.meta.dirname, "../.."), ".data");
const SRC = process.env.PHILANTHROPIA_HOSPITALS!;
const FILES = ["hospital_990", "hospital_990_facilities", "hospital_990_bonds", "hospital_990_people"];

const dest = join(DATA, "raw", "irs990");
mkdirSync(dest, { recursive: true });
for (const f of FILES) {
  const from = join(SRC, `${f}.parquet`);
  if (!existsSync(from)) {
    console.error(`missing ${from} in PHILANTHROPIA_HOSPITALS`);
    process.exit(1);
  }
  copyFileSync(from, join(dest, `${f}.parquet`));
  console.log(`copied ${f}.parquet`);
}

const filings = "hospital_990_filings.parquet";
if (existsSync(join(SRC, filings))) {
  copyFileSync(join(SRC, filings), join(dest, filings));
} else {
  const root = resolve(SRC, "../..").replaceAll("'", "''");
  const duck = await (await DuckDBInstance.create(":memory:", { threads: "4", memory_limit: "4GB" })).connect();
  await duck.run(`COPY (
    WITH hospitals AS (
      SELECT ein, tax_year, object_id FROM read_parquet('${root}/hospitals/hospital_org_year.parquet')
    ), roles AS (
      SELECT DISTINCT ein, tax_year, object_id FROM read_parquet('${root}/graph/person_roles.parquet')
      SEMI JOIN hospitals USING (ein)
      WHERE entity_type <> 'org' AND role IN ('leadership', 'highest_paid_employee')
    ), returns AS (
      SELECT * FROM read_parquet('${root}/graph/org_year.parquet')
      SEMI JOIN roles USING (ein, tax_year, object_id)
      WHERE tax_period_end IS NOT NULL
      QUALIFY row_number() OVER (PARTITION BY ein, tax_year ORDER BY tax_period_end DESC, object_id DESC) = 1
    ), headers AS (
      SELECT DISTINCT object_id, nullif(trim(concat_ws(' ', F9_00_ORG_NAME_L1, F9_00_ORG_NAME_L2)), '') AS name
      FROM read_parquet('${root}/releases/history/*/tables/F9-P00-T00-HEADER/*.parquet', union_by_name = true)
      SEMI JOIN returns USING (object_id)
    )
    SELECT f.ein, f.tax_year::SMALLINT AS tax_year, f.object_id, f.form, f.amended, h.object_id IS NOT NULL AS has_schedule_h,
      f.tax_period_end::DATE AS period_end, n.name, f.revenue, f.expenses, f.surplus, f.total_assets_eoy,
      f.liabilities_eoy, f.net_assets_eoy, f.cash_and_savings_eoy, f.employees, f.officer_comp
    FROM returns f JOIN headers n USING (object_id) LEFT JOIN hospitals h USING (ein, tax_year, object_id)
    ORDER BY f.ein, f.tax_year
  ) TO '${join(dest, filings).replaceAll("'", "''")}' (FORMAT PARQUET, COMPRESSION ZSTD)`);
  duck.closeSync();
}
