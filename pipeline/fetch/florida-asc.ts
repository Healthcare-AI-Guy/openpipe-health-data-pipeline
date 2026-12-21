import { join } from "node:path";
import { mkdirSync, renameSync, rmSync } from "node:fs";

const base = "https://quality.healthfinder.fl.gov/Facility-Provider/";
const out = join(process.env.PIPELINE_DATA_DIR ?? ".data", "raw/florida_asc.json");
const cache = out + ".profiles";
mkdirSync(cache, { recursive: true });

async function published(path: string, variable: string) {
  const html = await (await fetch(base + path)).text();
  return JSON.parse(html.split("const " + variable + " = ")[1].split("]];")[0] + "]]");
}

const [centers] = await published("ASC?type=1", "data");
const profiles = [];
for (const center of centers) {
  if (center.LicenseStatus !== "LICENSED" || center.IsClosed !== "False") continue;
  const id = center.LicenseID;
  const file = join(cache, id + ".json");
  if (!(await Bun.file(file).exists())) {
    const [[, profile], , principals] = await published("Profile/?LID=" + id, "profilelist");
    if (profile.LicenseID !== id || profile.FileNumber !== center.FileNumber) throw new Error("License mismatch " + id);
    const owners = [];
    for (const p of principals) if (p.CI_Type === "OWNER_CI" && Number(p.PctOwnership) > 0) owners.push(p);
    await Bun.write(file, JSON.stringify({ id, name: center.Name, street: center.Address, zip: center.Zip,
      phone: center.PhoneNumber, licensee: profile.Owner, owners }));
    await Bun.sleep(400);
  }
  profiles.push(await Bun.file(file).json());
}
await Bun.write(out + ".part", JSON.stringify(profiles));
renameSync(out + ".part", out);
rmSync(cache, { recursive: true });
