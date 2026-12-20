/**
 * FDA openFDA bulk downloads:
 *   - device/510k               Premarket notifications (510(k) clearances)
 *   - device/recall             Medical device recall records (with k_number, product_code, FEI)
 *   - device/enforcement        Medical device recall enforcement reports (Class I/II/III)
 *   - device/registrationlisting Medical device establishment registrations and listings
 *   - drug/shortages            FDA drug shortages (active, resolved, discontinued)
 *
 *   bun pipeline/fetch/openfda-batch6.ts
 *
 * openFDA publishes each dataset as one or two zipped JSON documents (`{"meta": ..., "results": [...]}`),
 * which expand to 1-2 GB uncompressed when the redundant nested `openfda` arrays are kept. This script
 * downloads each zip one at a time, streams the `results` array directly out of `unzip -p` with a
 * constant-memory scanner, keeps only the clean fields needed by the pipeline SQL, writes compact NDJSON
 * under `.data/raw/fda/`, and deletes the zip before moving on.
 */
import { spawn, spawnSync } from "node:child_process";
import { createWriteStream, existsSync, mkdirSync, renameSync, rmSync } from "node:fs";
import { dirname, join, resolve } from "node:path";

const DATA = process.env.PIPELINE_DATA_DIR ?? join(resolve(import.meta.dirname, "../.."), ".data");
const OUT_DIR = join(DATA, "raw", "fda");

type Task = {
  name: string;
  out: string;
  urls: string[];
  project: (r: Record<string, any>) => Record<string, unknown>;
};

const firstStr = (v: unknown): string | null => {
  if (typeof v === "string") return v.trim() || null;
  if (Array.isArray(v)) {
    for (const x of v) if (typeof x === "string" && x.trim()) return x.trim();
  }
  return null;
};

const joinStr = (v: unknown, sep = "; ", max = 10): string | null => {
  if (!Array.isArray(v)) return firstStr(v);
  const parts = [...new Set(v.map((x) => (typeof x === "string" ? x.trim() : "")).filter(Boolean))];
  return parts.length ? parts.slice(0, max).join(sep) : null;
};

const TASKS: Task[] = [
  {
    name: "510k",
    out: join(OUT_DIR, "device_510k.ndjson"),
    urls: ["https://download.open.fda.gov/device/510k/device-510k-0001-of-0001.json.zip"],
    project: (r) => ({
      k_number: firstStr(r.k_number),
      applicant: firstStr(r.applicant),
      device_name: firstStr(r.device_name),
      product_code: firstStr(r.product_code),
      decision_date: firstStr(r.decision_date),
      date_received: firstStr(r.date_received),
      decision_code: firstStr(r.decision_code),
      decision_description: firstStr(r.decision_description),
      clearance_type: firstStr(r.clearance_type),
      advisory_committee: firstStr(r.advisory_committee),
      advisory_committee_description: firstStr(r.advisory_committee_description),
      device_class: firstStr(r.openfda?.device_class),
      medical_specialty_description: firstStr(r.openfda?.medical_specialty_description),
      regulation_number: firstStr(r.openfda?.regulation_number),
      expedited_review_flag: firstStr(r.expedited_review_flag),
      third_party_flag: firstStr(r.third_party_flag),
      city: firstStr(r.city),
      state: firstStr(r.state),
      postal_code: firstStr(r.postal_code) ?? firstStr(r.zip_code),
      country_code: firstStr(r.country_code),
    }),
  },
  {
    name: "device_recalls",
    out: join(OUT_DIR, "device_recalls.ndjson"),
    urls: ["https://download.open.fda.gov/device/recall/device-recall-0001-of-0001.json.zip"],
    project: (r) => ({
      cfres_id: firstStr(r.cfres_id),
      product_res_number: firstStr(r.product_res_number),
      res_event_number: firstStr(r.res_event_number),
      recalling_firm: firstStr(r.recalling_firm),
      firm_fei_number: firstStr(r.firm_fei_number),
      product_code: firstStr(r.product_code),
      k_number: firstStr(r.k_numbers),
      pma_number: firstStr(r.pma_numbers),
      // About one recall in eight that cites a 510(k) cites several (up to 6 seen): keep them all.
      k_numbers: joinStr(r.k_numbers, ",", 100),
      pma_numbers: joinStr(r.pma_numbers, ",", 100),
      device_name: firstStr(r.openfda?.device_name),
      device_class: firstStr(r.openfda?.device_class),
      medical_specialty_description: firstStr(r.openfda?.medical_specialty_description),
      product_description: firstStr(r.product_description),
      reason_for_recall: firstStr(r.reason_for_recall),
      root_cause_description: firstStr(r.root_cause_description),
      recall_status: firstStr(r.recall_status),
      event_date_initiated: firstStr(r.event_date_initiated),
      event_date_posted: firstStr(r.event_date_posted),
      event_date_terminated: firstStr(r.event_date_terminated),
      product_quantity: firstStr(r.product_quantity),
      distribution_pattern: firstStr(r.distribution_pattern),
      city: firstStr(r.city),
      state: firstStr(r.state),
      postal_code: firstStr(r.postal_code),
    }),
  },
  {
    name: "device_enforcement",
    out: join(OUT_DIR, "device_enforcement.ndjson"),
    urls: ["https://download.open.fda.gov/device/enforcement/device-enforcement-0001-of-0001.json.zip"],
    project: (r) => ({
      recall_number: firstStr(r.recall_number),
      event_id: firstStr(r.event_id),
      classification: firstStr(r.classification),
      status: firstStr(r.status),
      voluntary_mandated: firstStr(r.voluntary_mandated),
      recalling_firm: firstStr(r.recalling_firm),
      product_description: firstStr(r.product_description),
      reason_for_recall: firstStr(r.reason_for_recall),
      recall_initiation_date: firstStr(r.recall_initiation_date),
      center_classification_date: firstStr(r.center_classification_date),
      report_date: firstStr(r.report_date),
      termination_date: firstStr(r.termination_date),
      product_quantity: firstStr(r.product_quantity),
      distribution_pattern: firstStr(r.distribution_pattern),
      city: firstStr(r.city),
      state: firstStr(r.state),
      postal_code: firstStr(r.postal_code),
      country: firstStr(r.country),
    }),
  },
  {
    name: "device_registrations",
    out: join(OUT_DIR, "device_registrations.v2.ndjson"),
    urls: [
      "https://download.open.fda.gov/device/registrationlisting/device-registrationlisting-0001-of-0002.json.zip",
      "https://download.open.fda.gov/device/registrationlisting/device-registrationlisting-0002-of-0002.json.zip",
    ],
    project: (r) => {
      const reg = r.registration ?? {};
      const oo = reg.owner_operator ?? {};
      const prod0 = Array.isArray(r.products) && r.products.length ? r.products[0] : {};
      const prodCodes = Array.isArray(r.products)
        ? [...new Set(r.products.map((p: any) => firstStr(p?.product_code)).filter(Boolean))]
        : [];
      return {
        registration_number: firstStr(reg.registration_number),
        fei_number: firstStr(reg.fei_number),
        status_code: firstStr(reg.status_code),
        reg_expiry_date_year: firstStr(reg.reg_expiry_date_year),
        initial_importer_flag: firstStr(reg.initial_importer_flag),
        firm_name: firstStr(reg.name),
        owner_operator_number: firstStr(oo.owner_operator_number),
        owner_operator_name: firstStr(oo.firm_name),
        establishment_type: joinStr(r.establishment_type),
        proprietary_name: joinStr(r.proprietary_name, "; ", 5),
        k_number: firstStr(r.k_number),
        pma_number: firstStr(r.pma_number),
        product_code: firstStr(prod0?.product_code),
        product_codes: prodCodes.length ? prodCodes.slice(0, 10).join(",") : null,
        device_name: firstStr(prod0?.openfda?.device_name),
        device_class: firstStr(prod0?.openfda?.device_class),
        medical_specialty_description: firstStr(prod0?.openfda?.medical_specialty_description),
        city: firstStr(reg.city),
        state: firstStr(reg.state_code),
        postal_code: firstStr(reg.postal_code) ?? firstStr(reg.zip_code),
        country_code: firstStr(reg.iso_country_code),
      };
    },
  },
  {
    name: "drug_shortages",
    out: join(OUT_DIR, "drug_shortages.ndjson"),
    urls: ["https://download.open.fda.gov/drug/shortages/drug-shortages-0001-of-0001.json.zip"],
    project: (r) => ({
      package_ndc: firstStr(r.package_ndc),
      generic_name: firstStr(r.generic_name),
      brand_name: firstStr(r.openfda?.brand_name),
      company_name: firstStr(r.company_name),
      status: firstStr(r.status),
      dosage_form: firstStr(r.dosage_form),
      presentation: firstStr(r.presentation),
      therapeutic_category: joinStr(r.therapeutic_category),
      shortage_reason: firstStr(r.shortage_reason),
      related_info: firstStr(r.related_info),
      availability: firstStr(r.availability),
      update_type: firstStr(r.update_type),
      initial_posting_date: firstStr(r.initial_posting_date),
      update_date: firstStr(r.update_date),
      discontinued_date: firstStr(r.discontinued_date),
      resolved_note: firstStr(r.resolved_note),
      application_number: firstStr(r.openfda?.application_number),
    }),
  },
];

/**
 * Stream-parse top-level JSON objects inside `"results": [ ... ]` from a readable byte stream
 * without loading the full openFDA JSON document into memory.
 */
async function streamZipResults(
  zipPath: string,
  writeObj: (obj: Record<string, any>) => void,
): Promise<number> {
  const child = spawn("unzip", ["-p", zipPath], { stdio: ["ignore", "pipe", "inherit"] });
  let count = 0;

  let foundResults = false;
  let headBuf = "";
  let inString = false;
  let escaped = false;
  let depth = 0;
  let collecting = false;
  let objChunks: string[] = [];

  const feed = (text: string) => {
    let i = 0;
    if (!foundResults) {
      headBuf += text;
      const m = headBuf.match(/"results"\s*:\s*\[/);
      if (!m || m.index === undefined) {
        if (headBuf.length > 65536) headBuf = headBuf.slice(-1024);
        return;
      }
      text = headBuf.slice(m.index + m[0].length);
      headBuf = "";
      foundResults = true;
    }

    let segStart = collecting ? 0 : -1;
    for (i = 0; i < text.length; i++) {
      const c = text.charCodeAt(i);
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (c === 92) {
          escaped = true;
        } else if (c === 34) {
          inString = false;
        }
        continue;
      }
      if (c === 34) {
        inString = true;
        continue;
      }
      if (c === 123) { // '{'
        if (depth === 0) {
          collecting = true;
          segStart = i;
          objChunks = [];
        }
        depth++;
      } else if (c === 125) { // '}'
        depth--;
        if (depth === 0 && collecting) {
          objChunks.push(text.slice(segStart, i + 1));
          const raw = objChunks.join("");
          objChunks = [];
          collecting = false;
          segStart = -1;
          writeObj(JSON.parse(raw));
          count++;
        }
      } else if (c === 93 && depth === 0) { // ']'
        return;
      }
    }
    if (collecting && segStart >= 0) objChunks.push(text.slice(segStart));
  };

  const decoder = new TextDecoder("utf-8");
  for await (const chunk of child.stdout) {
    feed(decoder.decode(chunk as Buffer, { stream: true }));
  }
  const rem = decoder.decode();
  if (rem) feed(rem);

  const code = await new Promise<number>((res) => child.on("close", (c) => res(c ?? 1)));
  if (code !== 0) throw new Error(`unzip exited with ${code} on ${zipPath}`);
  return count;
}

async function runTask(task: Task) {
  if (existsSync(task.out)) {
    console.log(`openfda ${task.name}: already exists (${task.out})`);
    return;
  }
  mkdirSync(dirname(task.out), { recursive: true });
  const part = `${task.out}.part`;
  const ws = createWriteStream(part, { encoding: "utf8" });
  let total = 0;
  try {
    for (let idx = 0; idx < task.urls.length; idx++) {
      const url = task.urls[idx];
      const zipPath = `${task.out}.part${idx}.zip`;
      console.log(`openfda ${task.name}: downloading ${url}`);
      const r = spawnSync("curl", ["-fsSL", "--retry", "5", "-A", "curl/8", "-o", zipPath, url], { stdio: "inherit" });
      if (r.status !== 0) throw new Error(`download failed: ${url}`);
      try {
        const n = await streamZipResults(zipPath, (obj) => {
          ws.write(JSON.stringify(task.project(obj)) + "\n");
        });
        total += n;
        console.log(`openfda ${task.name}: extracted ${n.toLocaleString()} rows from part ${idx + 1}/${task.urls.length}`);
      } finally {
        rmSync(zipPath, { force: true });
      }
    }
    await new Promise<void>((res, rej) => ws.end((err?: Error | null) => (err ? rej(err) : res())));
    renameSync(part, task.out);
    console.log(`openfda ${task.name}: wrote ${task.out} (${total.toLocaleString()} total rows)`);
  } catch (err) {
    ws.destroy();
    rmSync(part, { force: true });
    throw err;
  }
}

if (import.meta.main) {
  for (const task of TASKS) await runTask(task);
}
