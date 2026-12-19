/**
 * US Department of Labor, Office of Foreign Labor Certification: Labor Condition Application (LCA)
 * disclosure data for H-1B, H-1B1 and E-3 workers, one fiscal year.
 *
 *   bun pipeline/fetch/h1b-lca.ts
 *
 * DOL publishes one workbook per quarter (60 to 145 MB of xlsx, about 100 columns, every industry).
 * Each holds the applications decided in that quarter. This script downloads the four quarters of
 * LCA_FISCAL_YEAR one at a time, keeps the rows of health care employers (NAICS 62: ambulatory
 * care, hospitals, nursing and residential care, social assistance) and the columns in KEEP, and
 * deletes the workbook before fetching the next. It writes
 * .data/raw/risk/h1b_lca_fy<year>_naics62.csv, every value as text exactly as the workbook holds
 * it (dates are Excel serial numbers; pipeline/sql/h1b_lca.sql converts them).
 *
 * The employer's point of contact, the attorney and the preparer (names, phones, e-mail addresses)
 * are published in the workbook and deliberately not kept.
 *
 * dol.gov refuses browser-like and unknown user agents and accepts plain curl.
 */
import { DuckDBInstance } from "@duckdb/node-api";
import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync, renameSync, rmSync } from "node:fs";
import { dirname, join, resolve } from "node:path";

const DATA = process.env.PIPELINE_DATA_DIR ?? join(resolve(import.meta.dirname, "../.."), ".data");
export const LCA_FISCAL_YEAR = 2026;
const FILE = join(DATA, "raw", `risk/h1b_lca_fy${LCA_FISCAL_YEAR}_naics62.csv`);

/** Listed at https://www.dol.gov/agencies/eta/foreign-labor/performance (Disclosure Data, LCA Programs). */
export const lcaUrl = (fy: number, quarter: number) =>
  fy >= 2026 ? `https://www.dol.gov/media/LCA_Disclosure_Data_FY${fy}_Q${quarter}.xlsx` : `https://www.dol.gov/sites/dolgov/files/ETA/oflc/pdfs/LCA_Disclosure_Data_FY${fy}_Q${quarter}.xlsx`;

export const KEEP = [
  "CASE_NUMBER", "CASE_STATUS", "RECEIVED_DATE", "DECISION_DATE", "VISA_CLASS", "JOB_TITLE", "SOC_CODE", "SOC_TITLE", "FULL_TIME_POSITION",
  "BEGIN_DATE", "END_DATE", "TOTAL_WORKER_POSITIONS", "NEW_EMPLOYMENT", "CONTINUED_EMPLOYMENT", "CHANGE_EMPLOYER",
  "EMPLOYER_NAME", "TRADE_NAME_DBA", "EMPLOYER_CITY", "EMPLOYER_STATE", "EMPLOYER_POSTAL_CODE", "EMPLOYER_FEIN", "NAICS_CODE",
  "SECONDARY_ENTITY", "SECONDARY_ENTITY_BUSINESS_NAME", "WORKSITE_CITY", "WORKSITE_COUNTY", "WORKSITE_STATE", "WORKSITE_POSTAL_CODE",
  "WAGE_RATE_OF_PAY_FROM", "WAGE_RATE_OF_PAY_TO", "WAGE_UNIT_OF_PAY", "PREVAILING_WAGE", "PW_UNIT_OF_PAY", "PW_WAGE_LEVEL",
  "H_1B_DEPENDENT", "WILLFUL_VIOLATOR",
];

if (import.meta.main && !existsSync(FILE)) {
  mkdirSync(dirname(FILE), { recursive: true });
  const duck = await (await DuckDBInstance.create(":memory:", { threads: "4", memory_limit: "8GB" })).connect();
  await duck.run(`INSTALL excel; LOAD excel;`);
  await duck.run(`CREATE TABLE lca (fiscal_quarter VARCHAR, ${KEEP.map((c) => `"${c}" VARCHAR`).join(", ")})`);
  for (const quarter of [1, 2, 3, 4]) {
    const book = `${FILE}.q${quarter}.xlsx`;
    const url = lcaUrl(LCA_FISCAL_YEAR, quarter);
    console.log(`h1b lca: downloading ${url}`);
    const r = spawnSync("curl", ["-fsSL", "--retry", "5", "-A", "curl/8", "-o", book, url], { stdio: "inherit" });
    if (r.status !== 0) throw new Error(`download failed: ${url}`);
    try {
      await duck.run(
        `INSERT INTO lca SELECT 'FY${LCA_FISCAL_YEAR}Q${quarter}', ${KEEP.map((c) => `"${c}"`).join(", ")}
         FROM read_xlsx('${book}', all_varchar = true) WHERE NAICS_CODE LIKE '62%'`,
      );
    } finally {
      rmSync(book, { force: true });
    }
    const n = await duck.runAndReadAll(`SELECT count(*)::INT AS n FROM lca`);
    console.log(`h1b lca: ${n.getRowObjects()[0].n} health care rows after Q${quarter}`);
  }
  await duck.run(`COPY lca TO '${FILE}.part' (FORMAT csv, HEADER true)`);
  renameSync(`${FILE}.part`, FILE);
  console.log(`h1b lca: wrote ${FILE}`);
}
