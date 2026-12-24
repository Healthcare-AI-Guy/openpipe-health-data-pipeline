/**
 * SEC Form D: the notice a private company files when it raises money without going public. All filings since 2008
 * except pooled investment funds.
 *
 *   raw/form_d.parquet         one row per filing (first issuer), notices and amendments as filed
 *   raw/form_d_people.parquet  the executives, directors and promoters each filing names (no street addresses)
 *
 * Finished quarters come from the SEC's quarterly data sets. Newer filings are read one by one from EDGAR's daily index,
 * so a raise shows up the day after it is filed. The SEC wants a contact in the User-Agent and at most 10 requests a
 * second. Both are kept in FORM_D_DIR (never emptied with the raw files), so each file is downloaded once.
 */
import { DuckDBInstance } from "@duckdb/node-api";
import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readdirSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { RAW } from "../sources";

const data = process.env.PIPELINE_DATA_DIR ?? ".data";
const kept = process.env.FORM_D_DIR ?? join(data, "inputs/form_d");
if (!process.env.SEC_USER_AGENT) throw new Error("Set SEC_USER_AGENT to your name and email, such as \"Jane Doe jane@example.com\": the SEC refuses downloads without a contact");
const headers = { "User-Agent": process.env.SEC_USER_AGENT };
const FUND = "Pooled Investment Fund";

let slot = 0;
async function get(url: string, missing = false): Promise<Response | null> {
  for (let attempt = 1; ; attempt++) {
    slot = Math.max(slot + 125, Date.now()); // 8 a second
    await Bun.sleep(slot - Date.now());
    const res = await fetch(url, { headers, signal: AbortSignal.timeout(60_000) }).catch(() => undefined);
    if (res?.ok) return res;
    if (missing && res?.status === 404) return null;
    if (attempt === 5) throw new Error(`SEC answered ${res?.status ?? "nothing"}: ${url}`);
    await Bun.sleep(5000 * attempt);
  }
}

const decode = (s: string) => s.replace(/&(lt|gt|quot|apos|amp|#\d+|#x[\da-f]+);/gi, (_, e: string) =>
  e[0] === "#" ? String.fromCodePoint(e[1] === "x" ? parseInt(e.slice(2), 16) : Number(e.slice(1)))
    : ({ lt: "<", gt: ">", quot: '"', apos: "'", amp: "&" } as Record<string, string>)[e.toLowerCase()]).replace(/\s+/g, " ").trim();
const all = (xml: string, tag: string) => [...xml.matchAll(new RegExp(`<${tag}>([\\s\\S]*?)</${tag}>`, "g"))].map((m) => m[1]);
const one = (xml: string, tag: string) => decode(all(xml, tag)[0] ?? "") || null;

/** One EDGAR filing, with the column names of the quarterly data sets. */
export function parseFiling(xml: string, accession: string, filed: string) {
  const issuer = all(xml, "primaryIssuer")[0] ?? "";
  const offer = all(xml, "offeringData")[0] ?? "";
  const within = (tag: string, inner: string) => one(all(offer, tag)[0] ?? "", inner);
  return {
    ACCESSIONNUMBER: accession, FILED: filed, SUBMISSIONTYPE: one(xml, "submissionType"), CIK: one(issuer, "cik"), ENTITYNAME: one(issuer, "entityName"),
    PREVIOUSNAMES: [...new Set(["issuerPreviousNameList", "edgarPreviousNameList"].flatMap((t) => all(all(issuer, t)[0] ?? "", "(?:value|previousName)")).map(decode))].filter((n) => n && n !== "None").sort().join("; ") || null,
    CITY: one(issuer, "city"), STATEORCOUNTRY: one(issuer, "stateOrCountry"), ZIPCODE: one(issuer, "zipCode"), JURISDICTIONOFINC: one(issuer, "jurisdictionOfInc"),
    ENTITYTYPE: one(issuer, "entityType"), YEAROFINC_VALUE_ENTERED: one(all(issuer, "yearOfInc")[0] ?? "", "value"),
    INDUSTRYGROUPTYPE: one(offer, "industryGroupType"), REVENUERANGE: one(offer, "revenueRange"),
    FEDERALEXEMPTIONS_ITEMS_LIST: all(all(offer, "federalExemptionsExclusions")[0] ?? "", "item").map(decode).join(",") || null,
    PREVIOUSACCESSIONNUMBER: one(offer, "previousAccessionNumber"), SALE_DATE: within("dateOfFirstSale", "value"),
    ISEQUITYTYPE: one(offer, "isEquityType"), ISDEBTTYPE: one(offer, "isDebtType"), ISOPTIONTOACQUIRETYPE: one(offer, "isOptionToAcquireType"),
    ISBUSINESSCOMBINATIONTRANS: one(offer, "isBusinessCombinationTransaction"), MINIMUMINVESTMENTACCEPTED: one(offer, "minimumInvestmentAccepted"),
    TOTALOFFERINGAMOUNT: one(offer, "totalOfferingAmount"), TOTALAMOUNTSOLD: one(offer, "totalAmountSold"),
    TOTALNUMBERALREADYINVESTED: one(offer, "totalNumberAlreadyInvested"), SALESCOMM_DOLLARAMOUNT: within("salesCommissions", "dollarAmount"),
    FINDERSFEE_DOLLARAMOUNT: within("findersFees", "dollarAmount"),
    PEOPLE: all(xml, "relatedPersonInfo").map((p) => ({
      FIRSTNAME: one(p, "firstName"), MIDDLENAME: one(p, "middleName"), LASTNAME: one(p, "lastName"), CITY: one(p, "city"), STATEORCOUNTRY: one(p, "stateOrCountry"),
      RELATIONSHIPS: all(p, "relationship").map(decode).join(", ") || null, RELATIONSHIPCLARIFICATION: one(p, "relationshipClarification"),
    })),
  };
}

async function main() {
  for (const dir of [join(data, "raw"), join(kept, "quarters"), join(kept, "daily")]) mkdirSync(dir, { recursive: true });
  const put = (path: string, body: string | Uint8Array) => { writeFileSync(`${path}.part`, body); renameSync(`${path}.part`, path); };

  const listing = await (await get(RAW.form_d.url))!.text();
  const links = [...listing.matchAll(/href="(\/files\/[^"]*\/(\d{4}q[1-4])_d(?:_\d)?\.zip)"/g)];
  if (links.length < 75) throw new Error("The SEC page lists fewer Form D quarters than before");
  for (const [, path, quarter] of links) {
    const file = join(kept, "quarters", `${quarter}.zip`);
    if (!existsSync(file)) put(file, new Uint8Array(await (await get(`https://www.sec.gov${path}`))!.arrayBuffer()));
  }

  // Every quarter after the last finished one, day by day.
  const last = links.map((l) => l[2]).sort().at(-1)!;
  let [year, quarter] = [Number(last.slice(0, 4)), Number(last[5])];
  const now = new Date();
  while (year * 4 + quarter < now.getUTCFullYear() * 4 + Math.floor(now.getUTCMonth() / 3) + 1) {
    [year, quarter] = quarter === 4 ? [year + 1, 1] : [year, quarter + 1];
    const base = `https://www.sec.gov/Archives/edgar/daily-index/${year}/QTR${quarter}/`;
    const index = await get(base, true); // absent on the first days of a quarter
    for (const day of new Set([...(index ? await index.text() : "").matchAll(/form\.(\d{8})\.idx/g)].map((m) => m[1]))) {
      const file = join(kept, "daily", `${day}.ndjson`);
      if (existsSync(file)) continue;
      const lines = (await (await get(`${base}form.${day}.idx`))!.text()).split("\n").filter((l) => /^D(\/A)? /.test(l));
      const paths = new Map(lines.map((l) => l.match(/edgar\/data\/(\d+)\/([\d-]+)\.txt/)!).map((m) => [m[2], m[1]]));
      const filed = `${day.slice(0, 4)}-${day.slice(4, 6)}-${day.slice(6)}`;
      const filings = await Promise.all([...paths].map(async ([accession, cik]) => {
        const res = await get(`https://www.sec.gov/Archives/edgar/data/${cik}/${accession.replaceAll("-", "")}/primary_doc.xml`, true);
        if (!res) { console.warn(`Form D: ${accession} was withdrawn`); return []; }
        const row = parseFiling(await res.text(), accession, filed);
        if (!row.ENTITYNAME || !row.INDUSTRYGROUPTYPE) throw new Error(`Form D ${accession} could not be read`);
        return row.INDUSTRYGROUPTYPE === FUND ? [] : [row];
      }));
      put(file, filings.flat().map((r) => `${JSON.stringify(r)}\n`).join(""));
    }
  }

  const work = mkdtempSync(join(process.env.PIPELINE_TMP_DIR ?? tmpdir(), "form-d-"));
  for (const zip of readdirSync(join(kept, "quarters"))) execFileSync("unzip", ["-oqj", join(kept, "quarters", zip), "*.tsv", "-x", "*SIGNATURES.tsv", "*RECIPIENTS.tsv", "-d", join(work, zip.slice(0, 6))]);
  const db = await (await DuckDBInstance.create(":memory:")).connect();
  const tsv = (name: string) => `read_csv('${work}/*/${name}.tsv', delim = '\t', quote = '', header = true, all_varchar = true, null_padding = true, union_by_name = true)`;
  const columns = Object.keys(parseFiling("", "", "")).filter((c) => c !== "PEOPLE");
  const people = ["FIRSTNAME", "MIDDLENAME", "LASTNAME", "CITY", "STATEORCOUNTRY", "RELATIONSHIPS", "RELATIONSHIPCLARIFICATION"];
  const struct = (names: string[]) => names.map((c) => `${c}: 'VARCHAR'`).join(", ");
  await db.run(`CREATE TABLE daily AS SELECT * FROM read_json('${join(kept, "daily", "*.ndjson")}', format = 'newline_delimited',
    columns = {${struct(columns)}, PEOPLE: 'STRUCT(${people.map((c) => `${c} VARCHAR`).join(", ")})[]'})`);
  await db.run(`CREATE TABLE quarterly AS SELECT s.ACCESSIONNUMBER, coalesce(try_strptime(s.FILING_DATE, '%d-%b-%Y'), try_strptime(s.FILING_DATE, '%Y-%m-%d %H:%M:%S'))::DATE::VARCHAR AS FILED,
      nullif(list_aggregate(list_sort(list_distinct(list_filter([ISSUER_PREVIOUSNAME_1, ISSUER_PREVIOUSNAME_2, ISSUER_PREVIOUSNAME_3, EDGAR_PREVIOUSNAME_1, EDGAR_PREVIOUSNAME_2, EDGAR_PREVIOUSNAME_3],
        lambda n: n <> 'None'))), 'string_agg', '; '), '') AS PREVIOUSNAMES,
      ${columns.filter((c) => !["ACCESSIONNUMBER", "FILED", "PREVIOUSNAMES"].includes(c)).join(", ")}
    FROM ${tsv("FORMDSUBMISSION")} s JOIN ${tsv("OFFERING")} o USING (ACCESSIONNUMBER) JOIN ${tsv("ISSUERS")} i USING (ACCESSIONNUMBER)
    WHERE i.IS_PRIMARYISSUER_FLAG = 'YES' AND o.INDUSTRYGROUPTYPE <> '${FUND}'`);
  const write = async (sql: string, file: string) => {
    await db.run(`COPY (${sql}) TO '${join(data, "raw", file)}.part' (FORMAT parquet, COMPRESSION zstd)`);
    renameSync(join(data, "raw", `${file}.part`), join(data, "raw", file));
  };
  // The SEC's quarterly table repeats the previous person's middle name when someone has none, so a repeat is dropped.
  await write(`SELECT ACCESSIONNUMBER, row_number() OVER filing AS SEQ, FIRSTNAME,
      CASE WHEN MIDDLENAME IS DISTINCT FROM lag(MIDDLENAME) OVER filing THEN MIDDLENAME END AS MIDDLENAME, LASTNAME, CITY, STATEORCOUNTRY,
      nullif(concat_ws(', ', RELATIONSHIP_1, RELATIONSHIP_2, RELATIONSHIP_3), '') AS RELATIONSHIPS, RELATIONSHIPCLARIFICATION
    FROM ${tsv("RELATEDPERSONS")} WHERE ACCESSIONNUMBER IN (SELECT ACCESSIONNUMBER FROM quarterly)
    WINDOW filing AS (PARTITION BY ACCESSIONNUMBER ORDER BY RELATEDPERSON_SEQ_KEY::INT)
    UNION ALL SELECT ACCESSIONNUMBER, unnest(range(1, len(PEOPLE) + 1)), unnest(PEOPLE, recursive := true) FROM daily WHERE ACCESSIONNUMBER NOT IN (SELECT ACCESSIONNUMBER FROM quarterly)
    ORDER BY 1, 2`, "form_d_people.parquet");
  await write(`SELECT ${columns.join(", ")} FROM quarterly UNION ALL SELECT ${columns.join(", ")} FROM daily WHERE ACCESSIONNUMBER NOT IN (SELECT ACCESSIONNUMBER FROM quarterly) ORDER BY 1`, "form_d.parquet");
  rmSync(work, { recursive: true });
  console.log(`Form D: ${links.length} quarters, then daily filings through ${readdirSync(join(kept, "daily")).sort().at(-1)?.slice(0, 8) ?? "none"}`);
}

if (import.meta.main) await main();
