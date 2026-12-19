/**
 * CMS publishes most CSVs as UTF-8, but not all: the change-of-ownership extracts and the price
 * transparency enforcement list are Windows-1252 (a stray 0xA0 non-breaking space, 0x92 curly
 * apostrophes, 0xF1 for ñ). DuckDB's CSV reader takes UTF-8 only and stops at the first bad byte.
 *
 * `toUtf8` decodes a file as UTF-8 when it is valid UTF-8 and as Windows-1252 otherwise, so a file
 * that CMS later fixes (or one that already is UTF-8, like the QPP file) is never double-decoded.
 * Used by pipeline/run.ts for raw files declared with `utf8Copy`.
 */
export function toUtf8(bytes: Uint8Array): { text: string; encoding: "utf-8" | "windows-1252" } {
  let text: string;
  let encoding: "utf-8" | "windows-1252" = "utf-8";
  try {
    text = new TextDecoder("utf-8", { fatal: true }).decode(bytes);
  } catch {
    text = new TextDecoder("windows-1252").decode(bytes);
    encoding = "windows-1252";
  }
  // A byte-order mark would become part of the first column name.
  return { text: text.charCodeAt(0) === 0xfeff ? text.slice(1) : text, encoding };
}
