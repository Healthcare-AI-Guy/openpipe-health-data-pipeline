/**
 * ClinicalTrials.gov (National Library of Medicine), API v2: every interventional study with at
 * least one US site.
 *
 *   bun pipeline/fetch/ctgov.ts            download if missing, then flatten
 *   bun pipeline/fetch/ctgov.ts --flatten  rebuild the flattened files from the saved download
 *
 * Writes, under .data/raw:
 *   ctgov_studies.ndjson        one study per line, as the API returned it (the raw file, archived)
 *   ctgov/trials.ndjson         one row per study
 *   ctgov/sites.ndjson          one row per US site
 *   ctgov/investigators.ndjson  one row per named official or site investigator, with the parsed name
 *
 * Only names and roles are kept for people. The API also returns site contact phone numbers and
 * e-mail addresses; they are not requested.
 */
import { createWriteStream, existsSync, mkdirSync, renameSync } from "node:fs";
import { createInterface } from "node:readline";
import { createReadStream } from "node:fs";
import { join, resolve } from "node:path";
import { once } from "node:events";
import { orgKey, parsePersonName, uspsState } from "../names";

const DATA = process.env.PIPELINE_DATA_DIR ?? join(resolve(import.meta.dirname, "../.."), ".data");
const RAW = join(DATA, "raw");
const STUDIES = join(RAW, "ctgov_studies.ndjson");
const OUT = join(RAW, "ctgov");

export const CTGOV_API = "https://clinicaltrials.gov/api/v2/studies";
const FIELDS = [
  "NCTId", "BriefTitle", "OverallStatus", "StartDate", "PrimaryCompletionDate", "LastUpdatePostDate", "Phase", "EnrollmentCount",
  "Condition", "InterventionType", "InterventionName", "LeadSponsorName", "LeadSponsorClass",
  "OverallOfficialName", "OverallOfficialAffiliation", "OverallOfficialRole",
  "LocationFacility", "LocationCity", "LocationState", "LocationZip", "LocationCountry", "LocationStatus",
  "LocationContactName", "LocationContactRole",
];
const FILTER = "AREA[LocationCountry]United States AND AREA[StudyType]INTERVENTIONAL";

type Contact = { name?: string; role?: string };
type Location = { facility?: string; city?: string; state?: string; zip?: string; country?: string; status?: string; contacts?: Contact[] };
type Official = { name?: string; affiliation?: string; role?: string };
export type Study = {
  protocolSection?: {
    identificationModule?: { nctId?: string; briefTitle?: string };
    statusModule?: {
      overallStatus?: string;
      startDateStruct?: { date?: string };
      primaryCompletionDateStruct?: { date?: string };
      lastUpdatePostDateStruct?: { date?: string };
    };
    sponsorCollaboratorsModule?: { leadSponsor?: { name?: string; class?: string } };
    conditionsModule?: { conditions?: string[] };
    designModule?: { phases?: string[]; enrollmentInfo?: { count?: number } };
    armsInterventionsModule?: { interventions?: { type?: string; name?: string }[] };
    contactsLocationsModule?: { overallOfficials?: Official[]; locations?: Location[] };
  };
};

async function download() {
  mkdirSync(RAW, { recursive: true });
  const out = createWriteStream(`${STUDIES}.part`);
  let token: string | undefined;
  let n = 0;
  let total = 0;
  for (let page = 0; ; page++) {
    const url = new URL(CTGOV_API);
    url.searchParams.set("filter.advanced", FILTER);
    url.searchParams.set("fields", FIELDS.join(","));
    url.searchParams.set("pageSize", "1000");
    if (page === 0) url.searchParams.set("countTotal", "true");
    if (token) url.searchParams.set("pageToken", token);
    let body: { studies: Study[]; nextPageToken?: string; totalCount?: number } | undefined;
    for (let attempt = 0; attempt < 6 && !body; attempt++) {
      const res = await fetch(url, { headers: { "user-agent": "data-pipeline", accept: "application/json" } }).catch(() => null);
      if (res?.ok) body = (await res.json()) as typeof body;
      else await Bun.sleep(2000 * (attempt + 1));
    }
    if (!body) throw new Error(`ClinicalTrials.gov: page ${page} failed after retries`);
    if (body.totalCount) total = body.totalCount;
    for (const s of body.studies) if (!out.write(`${JSON.stringify(s)}\n`)) await once(out, "drain");
    n += body.studies.length;
    if (page % 10 === 0) console.log(`ctgov: ${n.toLocaleString()} of ${total.toLocaleString()} studies`);
    token = body.nextPageToken;
    if (!token) break;
    await Bun.sleep(150);
  }
  out.end();
  await once(out, "finish");
  if (total && n !== total) throw new Error(`ClinicalTrials.gov: got ${n} studies, the API reported ${total}`);
  renameSync(`${STUDIES}.part`, STUDIES);
  console.log(`ctgov: ${n.toLocaleString()} studies saved`);
}

/** Partial dates ("2024-03") become the first of the month; the API never gives a bare year here. */
const isoDate = (d?: string) => (d ? (/^\d{4}-\d{2}$/.test(d) ? `${d}-01` : /^\d{4}-\d{2}-\d{2}$/.test(d) ? d : /^\d{4}$/.test(d) ? `${d}-01-01` : null) : null);
const zip5 = (z?: string) => (z && /^\d{5}/.test(z.trim()) ? z.trim().slice(0, 5) : null);
const clean = (s?: string) => (s?.replace(/\s+/g, " ").trim() ? s.replace(/\s+/g, " ").trim() : null);

export type InvestigatorRow = {
  nct_id: string; source: "overall_official" | "site"; role: string | null; name: string; affiliation: string | null;
  facility: string | null; city: string | null; state: string | null; zip5: string | null;
  /** How the state was decided for a study-level official, who is published without an address. */
  state_basis: "site" | "affiliation_is_site" | "only_state" | null;
  first_name: string | null; last_name: string | null; first_key: string | null; last_key: string | null; physician: boolean | null;
};

/** One study to its trial row, its US sites and its named investigators. Pure. */
export function flattenStudy(study: Study) {
  const p = study.protocolSection ?? {};
  const nct = p.identificationModule?.nctId;
  if (!nct) return null;
  const us = (p.contactsLocationsModule?.locations ?? []).filter((l) => l.country === "United States");
  const sites = us.map((l) => ({
    nct_id: nct, facility: clean(l.facility), city: clean(l.city), state: uspsState(l.state), zip5: zip5(l.zip), status: l.status ?? null,
  }));
  const states = [...new Set(sites.map((s) => s.state).filter(Boolean))] as string[];
  const cities = [...new Set(sites.map((s) => `${s.city}|${s.state}`))];

  const person = (name: string) => {
    const n = parsePersonName(name);
    return { first_name: n?.first ?? null, last_name: n?.last ?? null, first_key: n?.firstKey ?? null, last_key: n?.lastKey ?? null, physician: n ? n.physician : null };
  };
  const investigators: InvestigatorRow[] = [];
  const seen = new Set<string>();
  const add = (row: InvestigatorRow) => {
    const key = [row.source, row.name.toUpperCase(), row.role, row.facility, row.city, row.state].join("|");
    if (!seen.has(key)) (seen.add(key), investigators.push(row));
  };
  for (const o of p.contactsLocationsModule?.overallOfficials ?? []) {
    const name = clean(o.name);
    if (!name) continue;
    const affiliation = clean(o.affiliation);
    // Study officials come with an affiliation, not an address. Place them only when the study leaves no doubt.
    const atSite = affiliation ? sites.filter((s) => s.facility && orgKey(s.facility) === orgKey(affiliation)) : [];
    const siteStates = [...new Set(atSite.map((s) => s.state))];
    let where: Pick<InvestigatorRow, "facility" | "city" | "state" | "zip5" | "state_basis"> = { facility: null, city: null, state: null, zip5: null, state_basis: null };
    if (atSite.length && siteStates.length === 1 && siteStates[0]) {
      const one = new Set(atSite.map((s) => s.city)).size === 1;
      where = { facility: atSite[0].facility, city: one ? atSite[0].city : null, state: siteStates[0], zip5: one ? atSite[0].zip5 : null, state_basis: "affiliation_is_site" };
    } else if (states.length === 1 && sites.every((s) => s.state)) {
      const one = cities.length === 1;
      where = { facility: one && sites.length === 1 ? sites[0].facility : null, city: one ? sites[0].city : null, state: states[0], zip5: one && sites.length === 1 ? sites[0].zip5 : null, state_basis: "only_state" };
    }
    add({ nct_id: nct, source: "overall_official", role: o.role ?? null, name, affiliation, ...where, ...person(name) });
  }
  for (const l of us) {
    for (const c of l.contacts ?? []) {
      const name = clean(c.name);
      if (!name || (c.role !== "PRINCIPAL_INVESTIGATOR" && c.role !== "SUB_INVESTIGATOR")) continue;
      const state = uspsState(l.state);
      add({
        nct_id: nct, source: "site", role: c.role, name, affiliation: null, facility: clean(l.facility), city: clean(l.city), state, zip5: zip5(l.zip),
        state_basis: state ? "site" : null, ...person(name),
      });
    }
  }
  const interventions = p.armsInterventionsModule?.interventions ?? [];
  const trial = {
    nct_id: nct,
    title: clean(p.identificationModule?.briefTitle),
    status: p.statusModule?.overallStatus ?? null,
    phase: p.designModule?.phases?.length ? p.designModule.phases.join("/") : null,
    start_date: isoDate(p.statusModule?.startDateStruct?.date),
    primary_completion_date: isoDate(p.statusModule?.primaryCompletionDateStruct?.date),
    last_update_date: isoDate(p.statusModule?.lastUpdatePostDateStruct?.date),
    enrollment: p.designModule?.enrollmentInfo?.count ?? null,
    conditions: (p.conditionsModule?.conditions ?? []).map((c) => c.trim()).filter(Boolean).join("; ") || null,
    intervention_types: [...new Set(interventions.map((i) => i.type).filter(Boolean))].join("; ") || null,
    interventions: [...new Set(interventions.map((i) => i.name?.trim()).filter(Boolean))].slice(0, 12).join("; ") || null,
    sponsor: clean(p.sponsorCollaboratorsModule?.leadSponsor?.name),
    sponsor_class: p.sponsorCollaboratorsModule?.leadSponsor?.class ?? null,
    us_sites: sites.length,
    us_states: states.length,
  };
  return { trial, sites, investigators };
}

async function flatten() {
  mkdirSync(OUT, { recursive: true });
  const files = { trials: "trials.ndjson", sites: "sites.ndjson", investigators: "investigators.ndjson" };
  const streams = Object.fromEntries(Object.entries(files).map(([k, f]) => [k, createWriteStream(join(OUT, `${f}.part`))]));
  const write = async (k: string, row: unknown) => {
    if (!streams[k].write(`${JSON.stringify(row)}\n`)) await once(streams[k], "drain");
  };
  const counts = { trials: 0, sites: 0, investigators: 0, parsed: 0 };
  for await (const line of createInterface({ input: createReadStream(STUDIES), crlfDelay: Infinity })) {
    if (!line) continue;
    const flat = flattenStudy(JSON.parse(line) as Study);
    if (!flat) continue;
    await write("trials", flat.trial);
    counts.trials++;
    for (const s of flat.sites) (await write("sites", s), counts.sites++);
    for (const i of flat.investigators) (await write("investigators", i), counts.investigators++, i.last_key && counts.parsed++);
  }
  for (const [k, s] of Object.entries(streams)) {
    s.end();
    await once(s, "finish");
    renameSync(join(OUT, `${files[k as keyof typeof files]}.part`), join(OUT, files[k as keyof typeof files]));
  }
  console.log(`ctgov: flattened ${JSON.stringify(counts)}`);
}

if (import.meta.main) {
  if (!existsSync(STUDIES)) await download();
  await flatten();
}
