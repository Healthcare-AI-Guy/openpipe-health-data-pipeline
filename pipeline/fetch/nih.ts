/**
 * NIH RePORTER (National Institutes of Health), API v2: funded projects at US organizations for
 * the fiscal years in NIH_FISCAL_YEARS.
 *
 *   bun pipeline/fetch/nih.ts
 *
 * Writes .data/raw/nih_projects.ndjson, one project per line as the API returned it.
 *
 * The API returns at most 15,000 records per search, so each fiscal year is fetched one state at a
 * time (no state has that many projects in a year) and the total is checked against what the API
 * reports for the whole year at US organizations.
 */
import { createWriteStream, existsSync, mkdirSync, renameSync } from "node:fs";
import { once } from "node:events";
import { join, resolve } from "node:path";

const DATA = process.env.PIPELINE_DATA_DIR ?? join(resolve(import.meta.dirname, "../.."), ".data");
const RAW = join(DATA, "raw");
const FILE = join(RAW, "nih_projects.ndjson");

export const NIH_API = "https://api.reporter.nih.gov/v2/projects/search";
export const NIH_FISCAL_YEARS = [2024, 2025, 2026, 2027];
const STATES =
  "AL AK AZ AR CA CO CT DE DC FL GA HI ID IL IN IA KS KY LA ME MD MA MI MN MS MO MT NE NV NH NJ NM NY NC ND OH OK OR PA RI SC SD TN TX UT VT VA WA WV WI WY PR GU VI AS MP".split(" ");
const FIELDS = [
  "ApplId", "SubprojectId", "FiscalYear", "ProjectNum", "CoreProjectNum", "ActivityCode", "AwardType", "Organization", "OrganizationType",
  "PrincipalInvestigators", "AgencyIcAdmin", "AwardAmount", "DirectCostAmt", "IndirectCostAmt", "ProjectTitle",
  "ProjectStartDate", "ProjectEndDate", "AwardNoticeDate", "IsActive",
];
const PAGE = 500;

type Page = { meta: { total: number }; results: { appl_id: number }[] };

async function search(criteria: Record<string, unknown>, offset: number, limit = PAGE): Promise<Page> {
  for (let attempt = 0; attempt < 8; attempt++) {
    const res = await fetch(NIH_API, {
      method: "POST",
      headers: { "content-type": "application/json", accept: "application/json", "user-agent": "data-pipeline" },
      body: JSON.stringify({ criteria, include_fields: FIELDS, offset, limit, sort_field: "appl_id", sort_order: "asc" }),
    }).catch(() => null);
    if (res?.ok) return (await res.json()) as Page;
    await Bun.sleep(3000 * (attempt + 1));
  }
  throw new Error(`NIH RePORTER: search failed after retries (${JSON.stringify(criteria)} offset ${offset})`);
}

if (import.meta.main && !existsSync(FILE)) {
  mkdirSync(RAW, { recursive: true });
  const out = createWriteStream(`${FILE}.part`);
  const seen = new Set<number>();
  for (const fy of NIH_FISCAL_YEARS) {
    let got = 0;
    for (const state of STATES) {
      const criteria = { fiscal_years: [fy], org_states: [state] };
      for (let offset = 0; ; offset += PAGE) {
        const page = await search(criteria, offset);
        if (page.meta.total > 14_999) throw new Error(`NIH RePORTER: ${state} FY${fy} has ${page.meta.total} projects, over the API's 15,000 cap; split it further`);
        for (const r of page.results) {
          if (seen.has(r.appl_id)) continue;
          seen.add(r.appl_id);
          got++;
          if (!out.write(`${JSON.stringify(r)}\n`)) await once(out, "drain");
        }
        await Bun.sleep(700); // NIH asks for no more than one request a second
        if (offset + PAGE >= page.meta.total) break;
      }
    }
    const whole = await search({ fiscal_years: [fy], org_countries: ["UNITED STATES"] }, 0, 1);
    console.log(`nih: FY${fy} ${got.toLocaleString()} projects fetched by state; the API reports ${whole.meta.total.toLocaleString()} at US organizations`);
  }
  out.end();
  await once(out, "finish");
  renameSync(`${FILE}.part`, FILE);
  console.log(`nih: ${seen.size.toLocaleString()} projects saved`);
}
