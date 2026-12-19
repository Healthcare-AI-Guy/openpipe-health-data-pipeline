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
