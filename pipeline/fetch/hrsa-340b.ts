import { chromium } from "playwright-core";
import { join } from "node:path";
import { renameSync } from "node:fs";
import { execFileSync } from "node:child_process";

const out = join(process.env.PIPELINE_DATA_DIR ?? ".data", "raw/hrsa_340b.ndjson");
const zip = process.env.HRSA_340B_EXPORT ?? out + ".zip";
if (!process.env.HRSA_340B_EXPORT) {
  const browser = await chromium.launch({ executablePath: Bun.which("chromium") ?? undefined });
  try {
    const page = await browser.newPage();
    await page.goto("https://340bopais.hrsa.gov/Reports");
    await page.waitForTimeout(3500); // The report button appears before Blazor attaches its click handler.
    const download = page.waitForEvent("download", { timeout: 120000 });
    await page.getByRole("button", { name: "Covered Entity Daily Export (JSON)", exact: true }).click();
    await (await download).saveAs(zip);
  } finally {
    await browser.close();
  }
}
const data = execFileSync("unzip", ["-p", zip, "OPA_CE_DAILY_PUBLIC.JSON"], { maxBuffer: 512 * 1024 * 1024 });
const writer = Bun.file(out + ".part").writer();
for (const e of JSON.parse(data.toString()).coveredEntities) {
  if (e.participating !== "TRUE") continue;
  const npis = [];
  for (const n of e.npiNumbers ?? []) npis.push(n.npiNumber);
  writer.write(JSON.stringify({ entity_id: e.id340B, entity_type: e.entityType, name: e.name, site: e.subName,
    start_date: e.participatingStartDate, ccn: e.cmsCertificationNumber, city: e.streetAddress?.city,
    state: e.streetAddress?.state, zip: e.streetAddress?.zip, npis }) + "\n");
}
await writer.end();
renameSync(out + ".part", out);
