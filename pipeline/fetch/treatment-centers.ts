/**
 * FindTreatment.gov (SAMHSA): every listed treatment facility, from its documented export, one JSON object per line.
 *
 * The national list shuffles entries between pages, so one pass repeats some facilities and misses about 370. Each
 * state fits on one page (California by kind of care), but state searches leave out about 160 opioid treatment
 * programs. So both are read, the national list in two orders, and the total is checked.
 */
import { join } from "node:path";

type Page = { recordCount: number; totalPages: number; rows: Record<string, unknown>[] };
const get = async (query: string): Promise<Page> => {
  for (let attempt = 1; ; attempt++) {
    try {
      const response = await fetch(`https://findtreatment.gov/locator/exportsAsJson/v2?pageSize=2000&sAddr=39.8,-98.6&${query}`, { signal: AbortSignal.timeout(120_000) });
      if (!response.ok) throw new Error(`FindTreatment.gov answered ${response.status}`);
      return (await response.json()) as Page;
    } catch (error) {
      if (attempt === 4) throw error;
      await new Promise((done) => setTimeout(done, attempt * 5000));
    }
  }
};
// A radius from the middle of the country wide enough to reach every state and territory.
const nation = "limitType=2&limitValue=20000000";
const { recordCount, totalPages } = await get(`page=1&${nation}`);
// 52 areas in the publisher's own numbering: the states, DC and Puerto Rico.
const queries = Array.from({ length: 52 }, (_, i) => ["", "&sType=sa", "&sType=mh"].map((kind) => `page=1&limitType=0&limitValue=${i + 1}${kind}`)).flat()
  .concat([0, 2].flatMap((sort) => Array.from({ length: totalPages }, (_, i) => `page=${i + 1}&sort=${sort}&${nation}`)));
const lines = new Set<string>();
await Promise.all([1, 2, 3, 4].map(async () => {
  for (let query = queries.pop(); query; query = queries.pop()) {
    // Row number and distance describe the search, not the facility.
    for (const { _irow, miles, services, ...row } of (await get(query)).rows)
      lines.add(JSON.stringify({ ...row, services: Object.fromEntries(((services ?? []) as { f2: string; f3: string }[]).map((s) => [s.f2, s.f3])) }));
  }
}));
// The publisher lists a few facilities twice, so slightly fewer than its own count is right.
if (lines.size < recordCount * 0.99) throw new Error(`Expected about ${recordCount} facilities, got ${lines.size}`);
await Bun.write(join(process.env.PIPELINE_DATA_DIR ?? ".data", "raw/samhsa_treatment.ndjson"), [...lines].sort().join("\n") + "\n");
