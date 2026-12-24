/** Take the source versions of the live release (openpipe.health) into sources.ts. Run daily by .github/workflows/update-sources.yml. */
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { RAW, REFRESH_PINS, type RefreshPin } from "./sources";

const res = await fetch("https://data.openpipe.health/source-versions.json");
if (!res.ok) throw new Error(`Source versions unavailable (${res.status})`);
const pins: Record<string, RefreshPin> = { ...REFRESH_PINS };
for (const [key, pin] of Object.entries((await res.json()) as Record<string, RefreshPin>)) {
  if (!RAW[key]) continue; // a source this repo does not have yet
  if (!/^https?:\/\/[^\s"'`\\]+$/.test(pin.url)) throw new Error(`Unexpected address for ${key}`);
  const clean: RefreshPin = { url: pin.url };
  for (const field of ["released", "period", "originalPeriod"] as const) {
    if (pin[field] === undefined) continue;
    if (!/^[\w .:+-]{1,60}$/.test(pin[field])) throw new Error(`Unexpected ${field} for ${key}`);
    clean[field] = pin[field];
  }
  pins[key] = clean;
}
const file = join(import.meta.dirname, "sources.ts");
const text = readFileSync(file, "utf8");
const block = /\/\* refresh pins \*\/ [\s\S]*? \/\* end refresh pins \*\//;
if (!block.test(text)) throw new Error("No refresh pins block in sources.ts");
writeFileSync(file, text.replace(block, () => `/* refresh pins */ ${JSON.stringify(pins, null, 2)} /* end refresh pins */`));
