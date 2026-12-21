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
  marketplace_providers_totals: {
    table: "marketplace_providers",
    sql: (from) => `SELECT year, registry_status, count(DISTINCT npi) AS providers, count(DISTINCT plan_id) AS plans FROM ${from} GROUP BY CUBE (year, registry_status)`,
  },
  marketplace_providers_counts: {
    table: "marketplace_providers",
    sql: (from) => `SELECT year, plan_id, registry_status, count(*) AS listed_providers FROM ${from} GROUP BY year, plan_id, registry_status`,
  },
  npd_practices_counts: {
    table: "npd_practices",
    sql: (from) => `SELECT organization_id, count(DISTINCT npi) AS clinicians FROM ${from} GROUP BY organization_id`,
  },
  medicaid_enrollment_counts: {
    table: "medicaid_enrollment",
    sql: (from) => `SELECT state, program, count(DISTINCT npi) AS providers FROM ${from} WHERE DATE '2024-12-31' BETWEEN observed_from AND observed_through GROUP BY state, program`,
  },
};
