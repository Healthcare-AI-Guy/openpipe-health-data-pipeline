/**
 * HHS Office for Civil Rights breach portal: breaches of unsecured protected health information
 * affecting 500 or more individuals.
 *
 *   bun pipeline/fetch/ocr-breaches.ts
 *
 * Writes .data/raw/risk/ocr_breaches.csv: the portal's own "Export as CSV" for each of its two
 * tabs, one after the other, with the tab as a first column (under_investigation: reported in the
 * last 24 months and still open; archive: resolved, or older than 24 months).
 *
 * The portal is a JSF application with no file URL, so the script does what the page's links do:
 * open the front page, follow "View HIPAA Breach Reports", press the CSV export, switch to the
 * Archive tab, press it again. Component ids (j_idt39 ...) are generated and change between
 * releases, so every id is read from the page by its label, never written here.
 *
 * It answers no challenge: if the portal shows a CAPTCHA or anything other than a CSV, it stops.
 */
import { existsSync, mkdirSync, renameSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";

const DATA = process.env.PIPELINE_DATA_DIR ?? join(resolve(import.meta.dirname, "../.."), ".data");
const FILE = join(DATA, "raw", "risk/ocr_breaches.csv");
const ORIGIN = "https://ocrportal.hhs.gov";
const FRONT = `${ORIGIN}/ocr/breach/breach_frontpage.jsf`;
const UA = "Mozilla/5.0 data-pipeline";

export const TABS = ["under_investigation", "archive"] as const;
/** The export's header. Two of its nine names are Java object ids, so columns are matched by position and these checked. */
export const EXPECTED_HEADER = ["State", "Covered Entity Type", "Individuals Affected", "Breach Submission Date", "Type of Breach", "Location of Breached Information"];

// ---------- parsing the page (pure, tested in ocr-breaches.test.ts) ----------

/** The current JSF view state, from a full page or from a partial (ajax) response. */
export function viewState(body: string): string {
  const m = body.match(/javax\.faces\.ViewState:\d+"\s+value="([^"]+)"/) ?? body.match(/javax\.faces\.ViewState:\d+"><!\[CDATA\[([^\]]+)\]\]>/);
  if (!m) throw new Error("OCR breach portal: no view state in the response");
  return m[1];
}

/** The id of the command link whose visible text is `label`. */
export function linkByText(html: string, label: string): string {
  const m = html.match(new RegExp(`\\{'(ocrForm:[\\w:]+)':'ocrForm:[\\w:]+'\\},''\\);return false">\\s*${label}`));
  if (!m) throw new Error(`OCR breach portal: no link "${label}"`);
  return m[1];
}

/** The id of the export link that wraps the icon with this alt text (CSV, XML, Excel, PDF). */
export function exportLink(body: string, alt: string): string {
  const m = body.match(new RegExp(`\\{'(ocrForm:[\\w:]+)':'ocrForm:[\\w:]+'\\},''\\);return false"><img[^>]*alt="${alt}"`));
  if (!m) throw new Error(`OCR breach portal: no "${alt}" export link`);
  return m[1];
}

/** The id of the tab view that holds the two report tabs. */
export function tabViewId(html: string): string {
  const m = html.match(/PrimeFaces\.cw\("TabView","[^"]+",\{id:"(ocrForm:[\w:]+)"/);
  if (!m) throw new Error("OCR breach portal: no tab view on the report page");
  return m[1];
}

/** Split CSV text into records: a line break inside a quoted field (the descriptions have many) does not end one. */
export function csvRecords(text: string): string[] {
  const out: string[] = [];
  let start = 0;
  let quoted = false;
  for (let i = 0; i < text.length; i++) {
    const ch = text[i];
    if (ch === '"') quoted = !quoted; // an escaped quote ("") flips twice
    else if (ch === "\n" && !quoted) {
      out.push(text.slice(start, i));
      start = i + 1;
    }
  }
  if (start < text.length) out.push(text.slice(start));
  return out;
}

/** One export with the tab prepended to every record. */
export function tagRows(csv: string, tab: string, withHeader: boolean): string {
  const [header, ...records] = csvRecords(csv.replace(/^﻿/, "").replace(/\r\n/g, "\n").trimEnd());
  for (const name of EXPECTED_HEADER) if (!header.includes(`"${name}"`)) throw new Error(`OCR breach portal: export has no "${name}" column`);
  const lines = records.map((r) => `"${tab}",${r}`);
  if (withHeader) lines.unshift(`"Portal Tab","Name of Covered Entity",${header.split(",").slice(1, 7).join(",")},"Business Associate Present","Web Description"`);
  return `${lines.join("\n")}\n`;
}

// ---------- the session ----------

const cookies = new Map<string, string>();

async function request(url: string, init: RequestInit = {}): Promise<Response> {
  for (let hop = 0; hop < 6; hop++) {
    const res = await fetch(url, {
      ...init,
      redirect: "manual",
      headers: { "user-agent": UA, cookie: [...cookies].map(([k, v]) => `${k}=${v}`).join("; "), ...(init.headers as Record<string, string> | undefined) },
    });
    for (const c of res.headers.getSetCookie()) {
      const [pair] = c.split(";");
      const eq = pair.indexOf("=");
      cookies.set(pair.slice(0, eq).trim(), pair.slice(eq + 1));
    }
    const next = res.headers.get("location");
    if (res.status < 300 || res.status >= 400 || !next) return res;
    url = new URL(next, url).toString();
    init = {}; // a redirect after a POST is followed with a GET
  }
  throw new Error("OCR breach portal: too many redirects");
}

function refuseChallenge(body: string) {
  if (/captcha/i.test(body)) throw new Error("OCR breach portal: the page asks for a CAPTCHA. Not answering it; download the export by hand or try again later.");
}

function form(fields: Record<string, string>): FormData {
  const f = new FormData();
  for (const [k, v] of Object.entries(fields)) f.set(k, v);
  return f;
}

async function exportCsv(reportUrl: string, state: string, link: string, tabs: string, index: number): Promise<string> {
  const res = await request(reportUrl, { method: "POST", body: form({ ocrForm: "ocrForm", "javax.faces.ViewState": state, [link]: link, [`${tabs}_activeIndex`]: String(index) }) });
  const body = await res.text();
  if (!res.ok || !(res.headers.get("content-type") ?? "").includes("text/csv")) {
    refuseChallenge(body);
    throw new Error(`OCR breach portal: the CSV export answered ${res.status} ${res.headers.get("content-type")}`);
  }
  return body;
}

if (import.meta.main && !existsSync(FILE)) {
  const front = await (await request(FRONT)).text();
  refuseChallenge(front);
  const open = linkByText(front, "View HIPAA Breach Reports");
  const reportRes = await request(FRONT, { method: "POST", body: form({ ocrForm: "ocrForm", "javax.faces.ViewState": viewState(front), [open]: open }) });
  const reportUrl = reportRes.url;
  const report = await reportRes.text();
  refuseChallenge(report);
  const tabs = tabViewId(report);

  // Tab 0, "Under Investigation", is the one the page opens on.
  const open24 = await exportCsv(reportUrl, viewState(report), exportLink(report, "CSV"), tabs, 0);

  // Switch to tab 1, "Archive": the same partial request the tab's click sends.
  const switched = await request(reportUrl, {
    method: "POST",
    headers: { "faces-request": "partial/ajax", "x-requested-with": "XMLHttpRequest", "content-type": "application/x-www-form-urlencoded; charset=UTF-8" },
    body: new URLSearchParams({
      "javax.faces.partial.ajax": "true",
      "javax.faces.source": tabs,
      "javax.faces.partial.execute": tabs,
      "javax.faces.partial.render": "ocrForm:breachReports ocrForm:results",
      "javax.faces.behavior.event": "tabChange",
      "javax.faces.partial.event": "tabChange",
      [`${tabs}_newTab`]: `${tabs}:archiveTab`,
      [`${tabs}_tabindex`]: "1",
      [`${tabs}_activeIndex`]: "1",
      ocrForm: "ocrForm",
      "javax.faces.ViewState": viewState(report),
    }).toString(),
  });
  const partial = await switched.text();
  if (!switched.ok) throw new Error(`OCR breach portal: switching to the Archive tab answered ${switched.status}`);
  const archive = await exportCsv(reportUrl, viewState(partial), exportLink(partial, "CSV"), tabs, 1);
  if (archive === open24) throw new Error("OCR breach portal: the Archive export is the same as the Under Investigation one; the tab did not switch");

  mkdirSync(dirname(FILE), { recursive: true });
  writeFileSync(`${FILE}.part`, tagRows(open24, TABS[0], true) + tagRows(archive, TABS[1], false));
  renameSync(`${FILE}.part`, FILE);
  console.log(`ocr breaches: wrote ${FILE}`);
}
