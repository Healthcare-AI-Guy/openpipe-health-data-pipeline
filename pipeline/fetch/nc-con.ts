import { execFileSync } from "node:child_process";
import { join } from "node:path";

const index = "https://info.ncdhhs.gov/dhsr/coneed/applicationlogs.html";
// The ten state logs use different PDF column positions. Bounds in points for
// facility, project type, description and analyst (the first excluded column).
const layouts = [
  ["December",399,490,515,643], ["November",420,477,516,634], ["October",393,468,501,628],
  ["Sept",449,516,554,642], ["Aug",542,630,665,821], ["July",411,471,506,628],
  ["May",402,475,512,644], ["April",435,480,515,638], ["March",399,455,497,667], ["February",427,490,525,684],
] as const;
const html = await (await fetch(index)).text();
const rows = [];
for (const [month, name, type, description, end] of layouts) {
  const link = [...html.matchAll(/href="(pdf\/applicationLogs\/2026\/[^"]+\.pdf[^"]*)"/gi)].find(m => m[1].includes(month));
  const url = new URL(link![1], index).href;
  const input = Buffer.from(await (await fetch(url)).arrayBuffer());
  const text = (format: string) => execFileSync("pdftotext", [format, "-", "-"], {input, encoding:"utf8"});
  const records = [...text("-layout").matchAll(/^ *[IVX]+ +([A-Za-z ]+?) +([A-Z]-\d+-\d\d) +([0-9/]+) +\$([0-9,]+) +.*? +(\d+\/\d+\/\d+) +(\d{6}) +/gmi)];
  for (const [page, xml] of text("-bbox").split("</page>").entries()) {
    const words = [...xml.matchAll(/<word xMin="([\d.]+)" yMin="([\d.]+)"[^>]*>([^<]*)<\/word>/g)]
      .map(m => ({x: +m[1], y: Math.round(+m[2]), value: m[3].replaceAll("&amp;", "&").replaceAll("&apos;", "'")}))
      .sort((a,b) => a.y - b.y || a.x - b.x);
    const fids = words.filter(w => w.x >= name - 40 && w.x < name && /^\d{6}$/.test(w.value));
    for (const [i, fid] of fids.entries()) {
      const [, county, project_id, received, cost, comments_due, facility_id] = records.shift()!;
      if (facility_id !== fid.value) throw new Error("Misaligned project " + project_id);
      const cell = (from: number, to: number) => words.filter(w => w.x >= from && w.x < to && w.y >= fid.y - 2 && w.y < (fids[i+1]?.y ?? Infinity) - 2).map(w => w.value).join(" ");
      rows.push({ project_id, county, facility_id, facility: cell(name,type), project_type: cell(type,description),
        proposal: cell(description,end), received, capital: +cost.replaceAll(",", ""), comments_due, source_url: url + "#page=" + (page+1) });
    }
  }
  if (records.length) throw new Error("Unmatched application in " + url);
}
await Bun.write(join(process.env.PIPELINE_DATA_DIR ?? ".data", "raw/nc_con.json"), JSON.stringify(rows));
