/**
 * US Census Bureau, American Community Survey (ACS) 5-Year Estimates (2020-2024):
 * demographics, age distribution (under 18, 65+, 75+), median household income, poverty,
 * and health insurance coverage at both County (SUMLEVEL 050) and ZCTA5 (SUMLEVEL 860) grains.
 *
 *   bun pipeline/fetch/census-acs.ts
 *
 * Census publishes the table-based Summary File as pipe-delimited `.dat` files covering every
 * geography level down to block groups (~600k rows each, 18-200 MB). This script downloads each
 * table one at a time, keeps only counties (`0500000US*`) and ZCTAs (`860Z200US*`), joins them
 * in DuckDB, writes two compact CSVs under `.data/raw/census/`, and deletes each `.dat` file
 * immediately so working disk stays small.
 */
import { DuckDBInstance } from "@duckdb/node-api";
import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync, renameSync, rmSync } from "node:fs";
import { dirname, join, resolve } from "node:path";

const DATA = process.env.PIPELINE_DATA_DIR ?? join(resolve(import.meta.dirname, "../.."), ".data");
export const ACS_YEAR = 2024;
const COUNTY_FILE = join(DATA, "raw", `census/acs_${ACS_YEAR}_5yr_county.csv`);
const ZCTA_FILE = join(DATA, "raw", `census/acs_${ACS_YEAR}_5yr_zcta.csv`);

const BASE = `https://www2.census.gov/programs-surveys/acs/summary_file/${ACS_YEAR}/table-based-SF`;
const URLS = {
  geos: `${BASE}/documentation/Geos${ACS_YEAR}5YR.txt`,
  b01001: `${BASE}/data/5YRData/acsdt5y${ACS_YEAR}-b01001.dat`,
  b01002: `${BASE}/data/5YRData/acsdt5y${ACS_YEAR}-b01002.dat`,
  b19013: `${BASE}/data/5YRData/acsdt5y${ACS_YEAR}-b19013.dat`,
  b17001: `${BASE}/data/5YRData/acsdt5y${ACS_YEAR}-b17001.dat`,
  b27001: `${BASE}/data/5YRData/acsdt5y${ACS_YEAR}-b27001.dat`,
};

function download(url: string, dest: string) {
  console.log(`census acs: downloading ${url}`);
  const r = spawnSync("curl", ["-fsSL", "--retry", "5", "-A", "curl/8", "-o", dest, url], { stdio: "inherit" });
  if (r.status !== 0) throw new Error(`download failed: ${url}`);
}

const num = (col: string) => `CASE WHEN TRY_CAST("${col}" AS DOUBLE) >= 0 THEN TRY_CAST("${col}" AS DOUBLE) END`;
const sumCols = (cols: string[]) => cols.map((c) => `coalesce(${num(c)}, 0)`).join(" + ");

const UNDER18_COLS = [
  "B01001_E003", "B01001_E004", "B01001_E005", "B01001_E006",
  "B01001_E027", "B01001_E028", "B01001_E029", "B01001_E030",
];
const AGE65_COLS = [
  "B01001_E020", "B01001_E021", "B01001_E022", "B01001_E023", "B01001_E024", "B01001_E025",
  "B01001_E044", "B01001_E045", "B01001_E046", "B01001_E047", "B01001_E048", "B01001_E049",
];
const AGE75_COLS = [
  "B01001_E023", "B01001_E024", "B01001_E025",
  "B01001_E047", "B01001_E048", "B01001_E049",
];
const UNINSURED_COLS = [
  "B27001_E005", "B27001_E008", "B27001_E011", "B27001_E014", "B27001_E017", "B27001_E020", "B27001_E023", "B27001_E026", "B27001_E029",
  "B27001_E033", "B27001_E036", "B27001_E039", "B27001_E042", "B27001_E045", "B27001_E048", "B27001_E051", "B27001_E054", "B27001_E057",
];

const GEO_FILTER = `(GEO_ID LIKE '0500000US%' OR GEO_ID LIKE '860Z200US%')`;

if (import.meta.main && (!existsSync(COUNTY_FILE) || !existsSync(ZCTA_FILE))) {
  mkdirSync(dirname(COUNTY_FILE), { recursive: true });
  const tmpDir = join(dirname(COUNTY_FILE), "_tmp");
  mkdirSync(tmpDir, { recursive: true });
  const instance = await DuckDBInstance.create(":memory:", { threads: "4", memory_limit: "2GB" });
  const duck = await instance.connect();
  try {
    // 1. Geography names and FIPS metadata for counties and ZCTAs
    const geosFile = join(tmpDir, "geos.txt");
    download(URLS.geos, geosFile);
    try {
      await duck.run(`
        CREATE TABLE geos AS
        SELECT
          GEO_ID AS geo_id,
          SUMLEVEL AS sumlevel,
          STUSAB AS state,
          NAME AS geo_name
        FROM read_csv('${geosFile}', delim = '|', header = true, all_varchar = true, ignore_errors = true)
        WHERE SUMLEVEL IN ('050', '860')
      `);
    } finally {
      rmSync(geosFile, { force: true });
    }

    // 2. B01001: total population and age brackets
    const b01001 = join(tmpDir, "b01001.dat");
    download(URLS.b01001, b01001);
    try {
      await duck.run(`
        CREATE TABLE t_age AS
        SELECT
          GEO_ID AS geo_id,
          TRY_CAST(B01001_E001 AS BIGINT) AS total_population,
          CAST(${sumCols(UNDER18_COLS)} AS BIGINT) AS pop_under_18,
          CAST(${sumCols(AGE65_COLS)} AS BIGINT) AS pop_65_plus,
          CAST(${sumCols(AGE75_COLS)} AS BIGINT) AS pop_75_plus
        FROM read_csv('${b01001}', delim = '|', header = true, all_varchar = true)
        WHERE ${GEO_FILTER}
      `);
    } finally {
      rmSync(b01001, { force: true });
    }

    // 3. B01002: median age
    const b01002 = join(tmpDir, "b01002.dat");
    download(URLS.b01002, b01002);
    try {
      await duck.run(`
        CREATE TABLE t_medage AS
        SELECT GEO_ID AS geo_id, ${num("B01002_E001")} AS median_age
        FROM read_csv('${b01002}', delim = '|', header = true, all_varchar = true)
        WHERE ${GEO_FILTER}
      `);
    } finally {
      rmSync(b01002, { force: true });
    }

    // 4. B19013: median household income (Census uses -666666666 for missing)
    const b19013 = join(tmpDir, "b19013.dat");
    download(URLS.b19013, b19013);
    try {
      await duck.run(`
        CREATE TABLE t_inc AS
        SELECT GEO_ID AS geo_id, CAST(${num("B19013_E001")} AS BIGINT) AS median_household_income
        FROM read_csv('${b19013}', delim = '|', header = true, all_varchar = true)
        WHERE ${GEO_FILTER}
      `);
    } finally {
      rmSync(b19013, { force: true });
    }

    // 5. B17001: poverty universe and below-poverty count
    const b17001 = join(tmpDir, "b17001.dat");
    download(URLS.b17001, b17001);
    try {
      await duck.run(`
        CREATE TABLE t_pov AS
        SELECT
          GEO_ID AS geo_id,
          CAST(${num("B17001_E001")} AS BIGINT) AS poverty_universe,
          CAST(${num("B17001_E002")} AS BIGINT) AS poverty_pop
        FROM read_csv('${b17001}', delim = '|', header = true, all_varchar = true)
        WHERE ${GEO_FILTER}
      `);
    } finally {
      rmSync(b17001, { force: true });
    }

    // 6. B27001: health insurance universe and uninsured count
    const b27001 = join(tmpDir, "b27001.dat");
    download(URLS.b27001, b27001);
    try {
      await duck.run(`
        CREATE TABLE t_ins AS
        SELECT
          GEO_ID AS geo_id,
          CAST(${num("B27001_E001")} AS BIGINT) AS insurance_universe,
          CAST(${sumCols(UNINSURED_COLS)} AS BIGINT) AS uninsured_pop
        FROM read_csv('${b27001}', delim = '|', header = true, all_varchar = true)
        WHERE ${GEO_FILTER}
      `);
    } finally {
      rmSync(b27001, { force: true });
    }

    const joined = (prefix: string) => `
      SELECT
        a.geo_id,
        g.state,
        g.geo_name,
        a.total_population,
        a.pop_under_18,
        a.pop_65_plus,
        a.pop_75_plus,
        ma.median_age,
        inc.median_household_income,
        p.poverty_universe,
        p.poverty_pop,
        i.insurance_universe,
        i.uninsured_pop
      FROM t_age a
      LEFT JOIN geos g ON g.geo_id = a.geo_id
      LEFT JOIN t_medage ma ON ma.geo_id = a.geo_id
      LEFT JOIN t_inc inc ON inc.geo_id = a.geo_id
      LEFT JOIN t_pov p ON p.geo_id = a.geo_id
      LEFT JOIN t_ins i ON i.geo_id = a.geo_id
      WHERE a.geo_id LIKE '${prefix}%'
      ORDER BY a.geo_id
    `;

    await duck.run(`COPY (${joined("0500000US")}) TO '${COUNTY_FILE}.part' (FORMAT csv, HEADER true)`);
    renameSync(`${COUNTY_FILE}.part`, COUNTY_FILE);
    const nc = await duck.runAndReadAll(`SELECT count(*)::INT AS n FROM read_csv('${COUNTY_FILE}', header = true)`);
    console.log(`census acs: wrote ${COUNTY_FILE} (${nc.getRowObjects()[0].n} counties)`);

    await duck.run(`COPY (${joined("860Z200US")}) TO '${ZCTA_FILE}.part' (FORMAT csv, HEADER true)`);
    renameSync(`${ZCTA_FILE}.part`, ZCTA_FILE);
    const nz = await duck.runAndReadAll(`SELECT count(*)::INT AS n FROM read_csv('${ZCTA_FILE}', header = true)`);
    console.log(`census acs: wrote ${ZCTA_FILE} (${nz.getRowObjects()[0].n} ZCTAs)`);
  } finally {
    duck.closeSync();
    rmSync(tmpDir, { recursive: true, force: true });
  }
}
