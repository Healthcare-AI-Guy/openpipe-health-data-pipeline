/**
 * Person-name parsing for sources that publish investigators as free text ("Jane A. Doe, MD, PhD",
 * "Doe, Jane", "Dr. Jane Doe"). ClinicalTrials.gov and NIH RePORTER carry no NPI, so the only way to
 * link an investigator to the NPI registry is by name, and that link is only as good as this parse.
 *
 * Deliberately conservative: anything that does not look like one person's first and last name
 * returns null and is never matched. The match itself (same state, exactly one registry entry with
 * that first and last name) is done in SQL on `firstKey` and `lastKey`: see
 * pipeline/sql/trial_investigators.sql and pipeline/sql/nih_grants.sql.
 */

/** Post-nominal letters, compared after periods and spaces are removed. */
const CREDENTIALS = new Set(
  `MD DO MBBS MBCHB MBBCH MDCM PHD DPHIL SCD DSC DRPH DMSC PSYD EDD PHARMD DDS DMD DPM OD DC DVM DNP DPT OTD AUD JD
   MPH MSPH MHS MHSC MHA MBA MS MSC MSCE MSCI MSCR MAS MA MPHIL MSN MSW MPA MPP MED MMSC MSE MSHS MSPT MSCS MPAS MTR MSCP
   BS BSC BA BSN RN NP FNP CRNP ARNP APRN APN ANP CNP CNM CNS CRNA PA PAC RPH RD RDN LD PT OT CCC SLP CCCSLP LCSW LMSW LPC LMFT
   FACS FACC FACP FAAP FAAN FAHA FASCO FACOG FACR FAAD FACEP FCCP FRCS FRCP FRCPC FRCSC FASN FAANS FSCAI FACE FIDSA FAAFP FAPA FACG AGAF
   CCRP CCRC CCRN CPI CIP CDE CDCES ABPP BCPS BCOP BCACP CPNP CGC ATC CSCS RRT RT RDMS OCN AOCN AOCNP ACNP AGNP AGACNP PMHNP WHNP DABR ABPN`
    .split(/\s+/)
    .filter(Boolean),
);
const PHYSICIAN = new Set(["MD", "DO", "MBBS", "MBCHB", "MBBCH", "MDCM"]);
const TITLES = new Set(["DR", "PROF", "PROFESSOR", "MR", "MRS", "MS", "MISS", "ASSOC", "ASSOCIATE", "ASSISTANT", "ASST"]);
const SUFFIXES = new Set(["JR", "SR", "II", "III", "IV"]);
const PARTICLES = new Set(["DE", "DEL", "DELLA", "DI", "DA", "DOS", "DU", "LA", "LE", "VAN", "VON", "DER", "DEN", "TER", "TEN", "ST", "SAN", "EL", "AL", "BIN", "ABU", "MAC", "MC"]);
/** Words that mean the "name" is a role, an office or a company, not a person. */
const NOT_A_PERSON =
  /\b(DIRECTOR|CLINICAL|TRIALS?|STUDY|STUDIES|MEDICAL|MEDICINE|CENTER|CENTRE|INC|LLC|LTD|CORP|PHARMA\w*|RESEARCH|MONITOR|CONTACT|TEAM|GROUP|OFFICE|INFORMATION|INFO|CALL|UNIVERSITY|HOSPITAL|INSTITUTE|LEAD|AFFAIRS|SPONSOR|MANAGER|OFFICER|CHAIR|DEPARTMENT|TRANSPARENCY|DISCLOSURE|PHYSICIAN|INVESTIGATORS?|COORDINATOR|GLOBAL|REGISTRY|SCIENCES?|THERAPEUTICS|BIO\w+|LABORATOR\w+|DEVELOPMENT|CENTRAL|SITE|PRINCIPAL|REFERENCE|RECRUIT\w*|EMAIL|TOLL|FREE|GMBH|COMPANY|FOUNDATION|ONCOLOGY|SERVICES?|PROGRAM|HEALTH|CARE|CLINIC|NETWORK|ALLIANCE|CONSORTIUM|ASSOCIATES)\b/;

export type ParsedName = {
  first: string;
  middle: string | null;
  last: string;
  suffix: string | null;
  credentials: string[];
  /** MD, DO or an equivalent medical degree was written after the name. */
  physician: boolean;
  /** Letters only, upper case: what the registry match compares. */
  firstKey: string;
  lastKey: string;
};

const fold = (s: string) =>
  s
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .replace(/[‘’]/g, "'")
    .toUpperCase();

/** Letters only. "O'Brien-Smith" and "OBRIEN SMITH" compare equal. */
export const nameKey = (s: string | null | undefined) => (s ? fold(s).replace(/[^A-Z]/g, "") : "");
/** First given name only: "Mary Ann" and "Mary" compare equal, as do "J. Robert" and "J". */
export const firstNameKey = (s: string | null | undefined) => nameKey((s ?? "").trim().split(/[\s.]+/).filter(Boolean)[0]);

const credentialOf = (token: string) => {
  const t = token.replace(/[.\s\-/]/g, "");
  return CREDENTIALS.has(t) ? t : null;
};

export function parsePersonName(raw: string | null | undefined): ParsedName | null {
  if (!raw) return null;
  let text = fold(raw).replace(/\(.*?\)/g, " ").replace(/\s+/g, " ").trim();
  if (!text || text.length > 80 || /[0-9@:;]/.test(text)) return null;

  // Comma-separated parts: credentials after the name, or "Last, First".
  const parts = text.split(",").map((p) => p.trim()).filter(Boolean);
  if (!parts.length) return null;
  const credentials: string[] = [];
  const nameParts: string[] = [];
  for (const [i, part] of parts.entries()) {
    const tokens = part.split(" ").filter(Boolean);
    const creds = tokens.map(credentialOf);
    if (i > 0 && creds.every(Boolean)) credentials.push(...(creds as string[]));
    else nameParts.push(part);
  }
  if (nameParts.length > 2) return null;
  // "Doe, Jane A": the family name comes first, alone before the comma.
  text = nameParts.length === 2 ? `${nameParts[1]} ${nameParts[0]}` : nameParts[0];
  if (NOT_A_PERSON.test(text)) return null;

  let tokens = text.split(" ").map((t) => t.replace(/\.+$/g, "")).filter(Boolean);
  while (tokens.length && TITLES.has(tokens[0].replace(/\./g, ""))) tokens.shift();
  // Trailing credentials and suffixes written without commas: "Jane Doe MD PhD", "John Doe Jr".
  let suffix: string | null = null;
  while (tokens.length > 2) {
    const last = tokens[tokens.length - 1];
    const cred = credentialOf(last);
    if (cred) credentials.unshift(cred);
    else if (SUFFIXES.has(last.replace(/\./g, ""))) suffix = last.replace(/\./g, "");
    else break;
    tokens.pop();
  }
  if (tokens.length < 2 || tokens.length > 5) return null;

  const first = tokens[0].replace(/\./g, "");
  // "Di Stasi", "van der Berg", "De La Cruz": the particles belong to the family name.
  let lastStart = tokens.length - 1;
  while (lastStart > 1 && PARTICLES.has(tokens[lastStart - 1])) lastStart--;
  const last = tokens.slice(lastStart).join(" ");
  const middle = tokens.slice(1, lastStart).join(" ").replace(/\./g, "") || null;
  const firstKey = firstNameKey(first);
  const lastKey = nameKey(last);
  // An initial is not a first name, and a credential is not a family name ("Jane MD").
  if (firstKey.length < 2 || lastKey.length < 2 || credentialOf(last) || PARTICLES.has(first) || !/^[A-Z][A-Z'\-]*$/.test(first)) return null;
  return { first, middle, last, suffix, credentials, physician: credentials.some((c) => PHYSICIAN.has(c)), firstKey, lastKey };
}

/** USPS code for a state name as ClinicalTrials.gov writes it ("North Carolina"). Null when it is not a US state or territory. */
const STATE_NAMES: Record<string, string> = {
  ALABAMA: "AL", ALASKA: "AK", ARIZONA: "AZ", ARKANSAS: "AR", CALIFORNIA: "CA", COLORADO: "CO", CONNECTICUT: "CT", DELAWARE: "DE",
  "DISTRICT OF COLUMBIA": "DC", FLORIDA: "FL", GEORGIA: "GA", HAWAII: "HI", IDAHO: "ID", ILLINOIS: "IL", INDIANA: "IN", IOWA: "IA",
  KANSAS: "KS", KENTUCKY: "KY", LOUISIANA: "LA", MAINE: "ME", MARYLAND: "MD", MASSACHUSETTS: "MA", MICHIGAN: "MI", MINNESOTA: "MN",
  MISSISSIPPI: "MS", MISSOURI: "MO", MONTANA: "MT", NEBRASKA: "NE", NEVADA: "NV", "NEW HAMPSHIRE": "NH", "NEW JERSEY": "NJ",
  "NEW MEXICO": "NM", "NEW YORK": "NY", "NORTH CAROLINA": "NC", "NORTH DAKOTA": "ND", OHIO: "OH", OKLAHOMA: "OK", OREGON: "OR",
  PENNSYLVANIA: "PA", "RHODE ISLAND": "RI", "SOUTH CAROLINA": "SC", "SOUTH DAKOTA": "SD", TENNESSEE: "TN", TEXAS: "TX", UTAH: "UT",
  VERMONT: "VT", VIRGINIA: "VA", WASHINGTON: "WA", "WEST VIRGINIA": "WV", WISCONSIN: "WI", WYOMING: "WY", "PUERTO RICO": "PR",
  GUAM: "GU", "VIRGIN ISLANDS": "VI", "U.S. VIRGIN ISLANDS": "VI", "AMERICAN SAMOA": "AS", "NORTHERN MARIANA ISLANDS": "MP",
};
export const uspsState = (name: string | null | undefined) => (name ? (STATE_NAMES[name.trim().toUpperCase()] ?? null) : null);

/** Organization names compared loosely: case, punctuation and a leading "The" do not matter. */
export const orgKey = (s: string | null | undefined) =>
  s ? fold(s).replace(/&/g, " AND ").replace(/[^A-Z0-9 ]/g, " ").replace(/^\s*THE\s+/, "").replace(/\s+/g, " ").trim() : "";
