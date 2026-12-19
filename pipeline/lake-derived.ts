export type Derived = { table: string; sql: (from: string) => string };

export const LAKE_DERIVED: Readonly<Record<string, Derived>> = {
  // The drug-name index the question resolver loads. Over the full Part D file it
  // costs ~30 s of CPU on every boot; precomputed it is ~5K rows.
  partd_drug_names: {
    table: "partd_drug",
    sql: (from) => `SELECT 'generic' AS by, generic_name AS name, CAST(NULL AS VARCHAR) AS generic, count(DISTINCT npi) AS prescribers, sum(tot_claims) AS claims
FROM ${from} GROUP BY generic_name
UNION ALL
SELECT 'brand' AS by, brand_name AS name, min(generic_name) AS generic, count(DISTINCT npi) AS prescribers, sum(tot_claims) AS claims
FROM ${from} GROUP BY brand_name`,
  },
};
