/**
 * Every public dataset the pipeline loads. URLs are versioned CMS download links;
 * refresh them from https://data.cms.gov/data.json (titles are "<name> : <date>").
 */
export type Raw = {
  file: string; // name under .data/raw
  url: string;
  /** For zip archives: member to extract (glob) and where it lands under .data/raw. A list when several members are needed. */
  extract?: { member: string; to: string } | { member: string; to: string }[];
  /**
   * For API sources with no file to download: a script (path from the repo root) that pages through
   * the API and writes `file`, plus any files it derives from it (`outputs`, under .data/raw).
   * `url` is then the API endpoint, kept for the catalog.
   */
  fetch?: { script: string; outputs?: string[] };
  /** Override the download User-Agent. The provider-data CDN refuses browser-like agents and accepts plain curl. */
  userAgent?: string;
  /**
   * Where a UTF-8 copy of the file lands under .data/raw, for files CMS publishes in Windows-1252
   * (PECOS extracts with a stray 0xA0 or 0xBF, hand-typed lists with curly quotes). DuckDB reads
   * UTF-8 only. The archived raw file stays exactly as published. See pipeline/encoding.ts.
   */
  utf8Copy?: string;
};

export type Dataset = {
  /** Postgres table and Parquet file name */
  table: string;
  title: string;
  publisher: string;
  url: string;
  version: string;
  dataYear: number;
  raw: string[]; // keys into RAW
  /** Tables that must already be transformed (rollups read their Parquet) */
  after?: string[];
  /**
   * The day the publisher released this file version, as YYYY-MM-DD. SQL reads it as {{released}} to
   * stamp an `as_of` column on rows that carry no date of their own. Only the signal tables use it.
   */
  released?: string;
  /**
   * false = lake only: the Parquet in Object Storage is the table and DuckDB queries it.
   * Default true = also loaded into Postgres as a gold table, because the API reads it by key or index.
   */
  gold?: boolean;
  /** Drop secondary indexes before the load and rebuild after. Worth it above ~1M rows. */
  bulk?: boolean;
  /**
   * Sort order of the Parquet file. Analytics reads it with DuckDB, which skips row groups whose
   * min/max exclude the filter, so sort by the columns questions filter on most.
   */
  sort?: string;
  /**
   * Extra copies of the same rows in another order, for keyed lookups the main sort cannot prune.
   * Each is written next to the main file as <table>_by_<name>.parquet and uploaded to lake/ with it.
   * Not a table: never loaded into Postgres, not in the catalog, not visible to model SQL.
   */
  layouts?: { name: string; sort: string }[];
};

const CMS = "https://data.cms.gov/sites/default/files";
/** CMS provider-data catalog (Care Compare). Refresh from https://data.cms.gov/provider-data/api/1/metastore/schemas/dataset/items */
const PD = "https://data.cms.gov/provider-data/sites/default/files/resources";
const PDC = "https://data.cms.gov/provider-data/sites/default/files/resources";
const CURL = "curl/8";

export const RAW: Record<string, Raw> = {
  service_2022: { file: "medicare_service_2022.csv", url: "https://data.cms.gov/sites/default/files/2025-11/53fb2bae-4913-48dc-a6d4-d8c025906567/MUP_PHY_R25_P05_V20_D22_Prov_Svc.csv" },
  service_2023: { file: "medicare_service_2023.csv", url: "https://data.cms.gov/sites/default/files/2025-04/e3f823f8-db5b-4cc7-ba04-e7ae92b99757/MUP_PHY_R25_P05_V20_D23_Prov_Svc.csv" },
  reassignment_10: { file: "legacy_reassignment_10.csv", url: "https://data.cms.gov/sites/default/files/2026-09/349c54ed-ea8e-4342-9468-31f25033da0d/revalidation_group_reassignment_pa_xref.csv", utf8Copy: "reassignment_10.csv" },
  reassignment_11: { file: "reassignment_11.csv", url: "https://data.cms.gov/sites/default/files/2026-11/5c295827-b56c-428f-81d6-0c673e3cc866/revalidation_group_reassignment_pa_xref.csv" },
  nppes_dec: { file: "npi_dec.zip", url: "https://download.cms.gov/nppes/NPPES_Data_Dissemination_December_2026_V2.zip", extract: { member: "npidata_pfile_*[0-9].csv", to: "npidata_dec.csv" } },
  lantern: { file: "lantern_org.csv", url: "https://lantern.healthit.gov/api/organizations/v1" },
  medicaid_enrollment: { file: "medicaid_enrollment.parquet", url: "https://stopendataprod.blob.core.windows.net/datasets/medicaid-provider-enrollment-segments/2026-07-24/dataset/medicaid-provider-enrollment-segments.parquet" },
  medicaid_ndc: { file: "medicaid_ndc.parquet", url: "https://stopendataprod.blob.core.windows.net/datasets/medicaid-provider-spending-ndc/2026-07-24/dataset/medicaid-provider-spending-ndc.parquet" },
  medicaid_provider: { file: "medicaid.parquet", url: "https://stopendataprod.blob.core.windows.net/datasets/medicaid-provider-spending/2026-02-09/dataset/medicaid-provider-spending.parquet" },
  qhp_network: { file: "network-puf.zip", url: "https://download.cms.gov/marketplace-puf/2026/network-puf.zip", extract: { member: "network-puf.csv", to: "network-puf.csv" } },
  qhp_plan: { file: "plan-attributes-puf.zip", url: "https://download.cms.gov/marketplace-puf/2026/plan-attributes-puf.zip", extract: { member: "plan-attributes-puf.csv", to: "plan-attributes-puf.csv" } },
  qhp_kaiser1: { file: "kaiser1.json", url: "https://healthy.kaiserpermanente.org/content/dam/kporg/data/or/providers.json" },
  qhp_hp1: { file: "hp1.json", url: "https://www.healthpartners.com/cms/ffm/PROVIDER.json" },
  qhp_mercy1: { file: "mercy1.json", url: "https://s3.us-west-2.amazonaws.com/prd2-directory-generation-service-machine-readable-json/MERCYCARE/providers.json" },
  qhp_net1: { file: "net1.json", url: "https://data.networkhealth.com/hix/providers.json" },
  qhp_orpay1: { file: "orpay1.json", url: "https://phppd.providence.org/json/providers_43111_EPO.json" },
  qhp_orpay2: { file: "orpay2.json", url: "https://phppd.providence.org/json/providers_53111_Choice.json" },
  qhp_orpay3: { file: "orpay3.json", url: "https://phppd.providence.org/json/providers_63111_Connect.json" },
  hpt_330030: { file: "hpt/330030.csv", url: "https://msc.rochesterregional.org/practitionerPortal/docs/MRF2026/150584188_newark-wayne-community-hospital_standardcharges.csv" },
  hpt_330073: { file: "hpt/330073.csv", url: "https://msc.rochesterregional.org/practitionerPortal/docs/MRF2026/160743029_united-memorial-medical-center_standardcharges.csv" },
  hpt_330125: { file: "hpt/330125.csv", url: "https://msc.rochesterregional.org/practitionerPortal/docs/MRF2026/160743134_rochester-general-hospital_standardcharges.csv" },
  hpt_330265: { file: "hpt/330265.csv", url: "https://msc.rochesterregional.org/practitionerPortal/docs/MRF2026/160743966_clifton-springs-hospital-and-clinic_standardcharges.csv" },
  hpt_330197: { file: "hpt/330197.csv", url: "https://msc.rochesterregional.org/practitionerPortal/docs/MRF2026/161012691_canton-potsdam-hospital_standardcharges.csv" },
  hpt_331315: { file: "hpt/331315.csv", url: "https://msc.rochesterregional.org/practitionerPortal/docs/MRF2026/464249555_gouverneur-hospital_standardcharges.csv" },
  hpt_331322: { file: "hpt/331322.csv", url: "https://msc.rochesterregional.org/practitionerPortal/docs/MRF2026/843134268_massena-hospital-inc_standardcharges.csv" },
  dol_5500: { file: "F_5500.zip", url: "https://askebsa.dol.gov/FOIA%20Files/2024/Latest/F_5500_2024_Latest.zip", extract: { member: "f_5500_2024_latest.csv", to: "f_5500_2024_latest.csv" } },
  dol_sch_a: { file: "F_SCH_A.zip", url: "https://askebsa.dol.gov/FOIA%20Files/2024/Latest/F_SCH_A_2024_Latest.zip", extract: { member: "F_SCH_A_2024_latest.csv", to: "F_SCH_A_2024_latest.csv" } },
  dol_sch_a_part1: { file: "F_SCH_A_PART1.zip", url: "https://askebsa.dol.gov/FOIA%20Files/2024/Latest/F_SCH_A_PART1_2024_Latest.zip", extract: { member: "F_SCH_A_PART1_2024_latest.csv", to: "F_SCH_A_PART1_2024_latest.csv" } },
  dol_sch_c_part1_item2: { file: "F_SCH_C_PART1_ITEM2.zip", url: "https://askebsa.dol.gov/FOIA%20Files/2024/Latest/F_SCH_C_PART1_ITEM2_2024_Latest.zip", extract: { member: "F_SCH_C_PART1_ITEM2_2024_latest.csv", to: "F_SCH_C_PART1_ITEM2_2024_latest.csv" } },
  dol_sch_c_part1_item2_codes: { file: "F_SCH_C_PART1_ITEM2_CODES.zip", url: "https://askebsa.dol.gov/FOIA%20Files/2024/Latest/F_SCH_C_PART1_ITEM2_CODES_2024_Latest.zip", extract: { member: "F_SCH_C_PART1_ITEM2_CODES_2024_latest.csv", to: "F_SCH_C_PART1_ITEM2_CODES_2024_latest.csv" } },
  hrsa_340b: { file: "hrsa_340b.ndjson", url: "https://340bopais.hrsa.gov/Reports", fetch: { script: "pipeline/fetch/hrsa-340b.ts" } },
  pubmed: { file: "pubmed_authors.json", url: "https://pubmed.ncbi.nlm.nih.gov/", fetch: { script: "pipeline/fetch/pubmed.ts" } },
  nc_con: { file: "nc_con.json", url: "https://info.ncdhhs.gov/dhsr/coneed/applicationlogs.html", fetch: { script: "pipeline/fetch/nc-con.ts" } },
  california_mcn: { file: "california_mcn.html", url: "https://hcai.ca.gov/affordability/ohca/assess-market-consolidation/material-change-transaction-notices-mcn-and-cost-and-market-impact-review-cmir/" },
  massachusetts_mcn: { file: "massachusetts_mcn.html", url: "https://masshpc.gov/moat/mcn-cmir/mcn-transactions" },
  oregon_hcmo: { file: "oregon_transactions.html", url: "https://www.oregon.gov/oha/HPA/HP/Pages/HCMO-transaction-notices-and-reviews.aspx" },
  florida_asc: { file: "florida_asc.json", url: "https://quality.healthfinder.fl.gov/Facility-Provider/ASC?type=1", fetch: { script: "pipeline/fetch/florida-asc.ts" } },
  nppes: {
    file: "nppes.zip",
    url: "https://download.cms.gov/nppes/NPPES_Data_Dissemination_November_2026_V2.zip",
    extract: ["npidata", "pl", "othername", "endpoint"].map(name => ({
      member: name + "_pfile_*[0-9].csv", to: "nppes/" + name + ".csv",
    })),
  },
  hcpcs_level_ii: {
    file: "hcpcs/october-2024.zip",
    url: "https://www.cms.gov/files/zip/october-2024-alpha-numeric-hcpcs-file.zip",
    extract: { member: "HCPC2024_OCT_ANWEB_v2.txt", to: "hcpcs/2024.txt" },
  },
  nucc: { file: "nucc_taxonomy.csv", url: "https://www.nucc.org/images/stories/CSV/nucc_taxonomy_261.csv" },
  medicare_provider: {
    file: "medicare_provider.csv",
    url: `${CMS}/2026-05/7323ba02-52e7-4a86-b2ce-ad210c25d9aa/MUP_PHY_R26_P05_V10_D24_Prov.csv`,
  },
  medicare_service: {
    file: "medicare_service.csv",
    url: `${CMS}/2026-05/b5ebab5a-f490-418a-9bce-4b9f31419356/PHY_R26_P05_V10_D24_Prov_Svc.csv`,
  },
  partd_drug: {
    file: "partd_drug.csv",
    url: `${CMS}/2026-05/0ae165f4-eb44-495d-8cac-67f4571b6b83/MUP_DPR_RY26_P04_V10_DY24_NPIBN.csv`,
  },
  partd_provider: {
    file: "partd_provider.csv",
    url: `${CMS}/2026-08/373e45e5-33ec-452c-9302-a4bdbc203459/mup_dpr_ry26_p04_v20_dy24_npi.csv`,
  },
  reassignment: {
    file: "reassignment.csv",
    url: `${CMS}/2026-11/d28a1c32-6cdf-4f32-bbee-94836e5db5e0/revalidation_group_reassignment_pa_xref.csv`,
  },
  hospital_enrollments: {
    file: "hospital_enrollments.csv",
    url: `${CMS}/2026-11/68a679e0-ec3c-4c6f-98cf-566084547755/Hospital_Enrollments_2026.11.12.csv`,
  },
  hospital_cost_report: {
    file: "hospital_cost_report.csv",
    url: `${CMS}/2026-10/46b1f5a0-a9dd-4431-beee-2ee7194b4135/CostReport_2024_Final.csv`,
  },
  hospital_owners: {
    file: "hospital_owners.csv",
    url: `${CMS}/2026-11/937b8468-6c43-423e-bdd0-853e3e969020/Hospital_Owners_2026.11.12.csv`,
  },
  open_payments: {
    file: "open_payments.zip",
    url: "https://download.cms.gov/openpayments/PGYR2024_P01232026_01102026.zip",
    extract: { member: "OP_DTL_GNRL_*.csv", to: "open_payments/general.csv" },
  },
  // ----- hospital and clinician account intelligence (Care Compare, ONC, HCRIS) -----
  facility_affiliation: { file: "facility_affiliation.csv", url: `${PD}/b7c4080ae144663e43353a9c35cd3f53_1793398546/Facility_Affiliation.csv` },
  care_general: { file: "care_general.csv", url: `${PD}/d3bf87c5505155f549d603688414f3c6_1793059553/Hospital_General_Information_2.csv`, userAgent: CURL },
  care_hcahps: { file: "care_hcahps.csv", url: `${PD}/78a50346fbe828ea0ce2837847af6a7c_1792599592/HCAHPS-Hospital.csv` },
  care_complications: { file: "care_complications.csv", url: `${PD}/6af7c44d77436e5a1caac3ce39a83fe9_1792599556/Complications_and_Deaths-Hospital.csv` },
  care_infections: { file: "care_infections.csv", url: `${PD}/43825e12dc0c923df9ba5cbdf473c9d5_1792599610/Healthcare_Associated_Infections-Hospital.csv` },
  care_unplanned: { file: "care_unplanned.csv", url: `${PD}/30edc1d0417a34b58affcc2495a02b0a_1792599927/Unplanned_Hospital_Visits-Hospital.csv` },
  care_timely: { file: "care_timely.csv", url: `${PD}/0437b5494ac61507ad90f2af6b8085a7_1792599910/Timely_and_Effective_Care-Hospital.csv` },
  care_spending: { file: "care_spending.csv", url: `${PD}/69874ce604586980ac088283c1b35095_1792599862/Medicare_Hospital_Spending_Per_Patient-Hospital.csv` },
  // ONC's own join of CMS Promoting Interoperability attestations to the Certified Health IT Product List.
  onc_pi_chpl: {
    file: "onc_pi_chpl.csv",
    url: "https://healthit.gov/wp-content/uploads/data/datasets/hospital-promoting-interoperability-chpl-linkage.csv",
  },
  // Medicare cost reports (form 2552-10), alphanumeric worksheet values: S-2 names the chain home office.
  hcris_alpha: {
    file: "hcris_hosp10_fy2024.zip",
    url: "https://downloads.cms.gov/FILES/HCRIS/HOSP10FY2024.ZIP",
    extract: { member: "HOSP10_2024_alpha.csv", to: "hcris/hosp10_2024_alpha.csv" },
  },
  inpatient_drg: {
    file: "inpatient_drg.csv",
    url: `${CMS}/2026-04/828defb5-c9e6-4442-8c1b-f27bc0799daf/MUP_INP_RY26_P03_V10_DY24_PrvSvc.CSV`,
  },
  // ---------- hospital and facility financials (cost reports, IPPS, pay-for-performance, service areas) ----------
  // Cost report extracts, one file per federal fiscal year the reporting period begins in. FY2024
  // hospitals is `hospital_cost_report` above. Refresh: https://data.cms.gov/data.json ("Hospital Provider Cost Report : <date>").
  hcr_2020: { file: "cost/hospital_2020.csv", url: `${CMS}/2026-09/3751e76b-c99e-48d0-b1e5-0706d9eeaf4d/CostReport_2020_Final.csv`, userAgent: CURL },
  hcr_2021: { file: "cost/hospital_2021.csv", url: `${CMS}/2026-10/8b21076c-309e-4eff-a3fe-bd11dff527ca/CostReport_2021_Final.csv`, userAgent: CURL },
  hcr_2022: { file: "cost/hospital_2022.csv", url: `${CMS}/2026-10/1be4ec08-6d9d-4e05-b871-c4d74fe81089/CostReport_2022_Final.csv`, userAgent: CURL },
  hcr_2023: { file: "cost/hospital_2023.csv", url: `${CMS}/2026-10/e48e1326-aeeb-4ad4-acf6-a506871b6d20/CostReport_2023_Final.csv`, userAgent: CURL },
  snf_cost_2020: { file: "cost/snf_2020.csv", url: `${CMS}/2026-10/2864e666-792a-48e1-ac86-c7278f734248/CostReportsnf_Final_20.csv`, userAgent: CURL },
  snf_cost_2021: { file: "cost/snf_2021.csv", url: `${CMS}/2026-10/c350f0fb-2a5b-4ac0-8580-a0fcb723c0d1/CostReportsnf_Final_21.csv`, userAgent: CURL },
  snf_cost_2022: { file: "cost/snf_2022.csv", url: `${CMS}/2026-10/26be4bfd-57e0-4621-8340-090f0dda2909/CostReportsnf_Final_22.csv`, userAgent: CURL },
  snf_cost_2023: { file: "cost/snf_2023.csv", url: `${CMS}/2026-10/a3055a9a-a1db-4b01-956f-2492479d157f/CostReportsnf_Final_23.csv`, userAgent: CURL },
  snf_cost_2024: { file: "cost/snf_2024.csv", url: `${CMS}/2026-10/0f2b9acd-7ed2-4984-b0d7-6ec003493c1c/CostReportsnf_Final_24.csv`, userAgent: CURL },
  hha_cost_2020: { file: "cost/hha_2020.csv", url: `${CMS}/2026-09/77f9d993-c2de-4e44-b55f-51be1ff4fe48/CostReporthha_Final_20.csv`, userAgent: CURL },
  hha_cost_2021: { file: "cost/hha_2021.csv", url: `${CMS}/2026-10/ff7852bf-71e4-4d9f-838b-413062d96687/CostReporthha_Final_21.csv`, userAgent: CURL },
  hha_cost_2022: { file: "cost/hha_2022.csv", url: `${CMS}/2026-10/8662949d-ea6b-44a0-a9b8-e59712326b16/CostReporthha_Final_22.csv`, userAgent: CURL },
  hha_cost_2023: { file: "cost/hha_2023.csv", url: `${CMS}/2026-10/ce1d6b88-cdcd-49d5-a091-7f245370b545/CostReporthha_Final_23.csv`, userAgent: CURL },
  hha_cost_2024: { file: "cost/hha_2024.csv", url: `${CMS}/2026-09/8ee21209-1a1f-4564-abfb-b83d2fef37a8/CostReport_HHA_2024.csv`, userAgent: CURL },
  // IPPS final rule files: https://www.cms.gov/medicare/payment/prospective-payment-systems/acute-inpatient-pps (the fiscal year's "final rule home page").
  ipps_impact: {
    file: "hfin/ipps_impact_fy2027.zip",
    url: "https://www.cms.gov/files/zip/fy2027-ipps-fr-impact-file.zip",
    extract: { member: "FY 2027 IPPS Impact File - Correction Notice.txt", to: "hfin/ipps_impact_fy2027.txt" },
    userAgent: CURL,
  },
  // Table 16B: the actual Hospital VBP adjustment factors, posted after the final rule.
  vbp_factors_fy2026: {
    file: "hfin/vbp_factors_fy2026.zip",
    url: "https://www.cms.gov/files/zip/fy2026-ipps-table-16b.zip",
    extract: { member: "*16B.txt", to: "hfin/vbp_factors_fy2026.txt" },
    userAgent: CURL,
  },
  vbp_factors_fy2027: {
    file: "hfin/vbp_factors_fy2027.zip",
    url: "https://www.cms.gov/files/zip/fy2027-ipps-fr-table-16b.zip",
    extract: { member: "*16B.txt", to: "hfin/vbp_factors_fy2027.txt" },
    userAgent: CURL,
  },
  hac_fy2026: { file: "hfin/hac_fy2026.csv", url: `${PD}/74be67fd6833391f578abb5605d03ce6_1770163605/FY_2026_HAC_Reduction_Program_Hospital.csv`, userAgent: CURL },
  hvbp_tps: { file: "hfin/hvbp_tps.csv", url: `${PD}/5551d4839c1dd75e3f7fe1310a1e2369_1770163628/hvbp_tps.csv`, userAgent: CURL },
  hospital_service_area: { file: "hfin/hospital_service_area.csv", url: `${CMS}/2026-06/5c0137be-b61d-4493-af6b-63a79b4a314c/Hospital_Service_Area_2025.csv`, userAgent: CURL },
  outpatient_apc: { file: "hfin/outpatient_apc.csv", url: `${CMS}/2026-06/794975f5-e335-4cbf-8e87-982c834a9639/MUP_OUT_RY26_P04_V10_DY24_Prov_Svc.csv`, userAgent: CURL },
  // ---------- non-hospital facilities (facilities.sql and its detail tables) ----------
  // Care Compare listings: https://data.cms.gov/provider-data/api/1/metastore/schemas/dataset/items
  fac_nh_provider_info: { file: "fac/nh_provider_info.csv", url: `${PDC}/9922f04cf94ba3989edb593db05b27b8_1795025715/NH_ProviderInfo_Nov2026.csv`, userAgent: CURL },
  fac_nh_ownership: { file: "fac/nh_ownership.csv", url: `${PDC}/9d2e0164af8e857f36b9289e121d2123_1795025714/NH_Ownership_Nov2026.csv`, userAgent: CURL },
  fac_hh_provider: { file: "fac/hh_provider.csv", url: `${PDC}/92900270a41131976715718c15738673_1791237945/HH_Provider_Oct2026.csv`, userAgent: CURL },
  fac_hospice_general: { file: "fac/hospice_general.csv", url: `${PDC}/a41ea139a065bf901e922147ddda6ff2_1793909115/Hospice_General-Information_Nov2026.csv`, userAgent: CURL },
  fac_hospice_provider: { file: "fac/hospice_provider.csv", url: `${PDC}/ed14438b37ea4c056fef1807c5f1bf35_1793909114/Hospice_Provider_Nov2026.csv`, userAgent: CURL },
  fac_hospice_cahps: { file: "fac/hospice_cahps.csv", url: `${PDC}/1f9a6acd9b10c0383832ee601b9578c3_1793909116/Provider_CAHPS_Hospice_Survey_Data_Nov2026.csv`, userAgent: CURL },
  fac_dialysis_facility: { file: "fac/dialysis_facility.csv", url: `${PDC}/610e4ab03db86f9cfac93530c3ba5a7c_1792706819/DFC_FACILITY_2.csv`, userAgent: CURL },
  fac_asc_facility: { file: "fac/asc_facility.csv", url: `${PDC}/c3d535fe5b6ca25a60a2f8108882bef7_1793153143/ASC_Facility_2.csv`, userAgent: CURL },
  fac_irf_general: { file: "fac/irf_general.csv", url: `${PDC}/dfc1c2f6b3882096ee5eff28272b1028_1788977188/Inpatient_Rehabilitation_Facility-General_Information_Sep2026.csv`, userAgent: CURL },
  fac_irf_provider_data: { file: "fac/irf_provider_data.csv", url: `${PDC}/951b6ffd298db4857dd89edc81ee1364_1789157136/Inpatient_Rehabilitation_Facility-Provider_Data_Sep2026_2.csv`, userAgent: CURL },
  fac_ltch_general: { file: "fac/ltch_general.csv", url: `${PDC}/2b538c65447e4897d75b0365b394e49b_1788977190/Long-Term_Care_Hospital-General_Information_Sep2026.csv`, userAgent: CURL },
  fac_ltch_provider_data: { file: "fac/ltch_provider_data.csv", url: `${PDC}/5138c2286fd92faaef3ab3b52002b463_1789157140/Long-Term_Care_Hospital-Provider_Data_Sep2026_2.csv`, userAgent: CURL },
  // Provider of Services, iQIES: every certified non-hospital facility with its type code.
  fac_pos_iqies: { file: "fac/pos_iqies.csv", url: `${CMS}/2026-10/d7e32873-6bf0-4719-9048-376972900d5c/POS_iQIES.DATA.Q3_2026.csv` },
  // PECOS enrollments (CCN to NPI and legal entity) and owners, five provider types.
  fac_snf_enrollments: { file: "fac/snf_enrollments.csv", url: `${CMS}/2026-11/f7ae8d2f-bd31-4729-b735-f47190393f15/SNF_Enrollments_2026.11.12.csv` },
  fac_snf_owners: { file: "fac/snf_owners.csv", url: `${CMS}/2026-11/474b2361-b502-4ef9-8817-fff94d642bb3/SNF_All_Owners_2026.11.12.csv` },
  fac_hha_enrollments: { file: "fac/hha_enrollments.csv", url: `${CMS}/2026-10/0089fc1e-f43a-4c6d-b50c-8f1a208c1c7c/HHA_Enrollments_2026.09.29.csv` },
  fac_hha_owners: { file: "fac/hha_owners.csv", url: `${CMS}/2026-10/6d2a7d24-bae8-4b7a-a963-c2780958ae87/HHA_All_Owners_2026.09.29.csv` },
  fac_hospice_enrollments: { file: "fac/hospice_enrollments.csv", url: `${CMS}/2026-10/e9ba26c4-dca7-4c06-8ab8-06521b46bd4f/Hospice_Enrollments_2026.09.29.csv` },
  fac_hospice_owners: { file: "fac/hospice_owners.csv", url: `${CMS}/2026-10/6dd81674-c8fa-4314-9023-eb24163e9353/Hospice_All_Owners_2026.09.29.csv` },
  fac_fqhc_enrollments: { file: "fac/fqhc_enrollments.csv", url: `${CMS}/2026-10/4d4824fe-c740-4136-9163-f86ca8fa6d01/FQHC_Enrollments_2026.09.29.csv` },
  fac_fqhc_owners: { file: "fac/fqhc_owners.csv", url: `${CMS}/2026-10/9cbc7db8-1bef-492f-a72f-ca13d9f76cfb/FQHC_All_Owners_2026.09.29.csv` },
  fac_rhc_enrollments: { file: "fac/rhc_enrollments.csv", url: `${CMS}/2026-10/4ec65b51-2bb3-452b-8979-d96741c570ea/RHC_Enrollments_2026.09.29.csv` },
  fac_rhc_owners: { file: "fac/rhc_owners.csv", url: `${CMS}/2026-10/810cb456-60a6-40dc-900c-25cf7d1caac4/RHC_All_Owners_2026.09.29.csv` },
  // Medicare Post-Acute Care Utilization by provider, 2024.
  fac_pac_snf: { file: "fac/pac_snf.csv", url: `${CMS}/2026-07/aef4ec54-f674-41a1-9abb-b10e084910ab/RY26_PACPUF_SNF_2024_main_S.csv` },
  fac_pac_hh: { file: "fac/pac_hh.csv", url: `${CMS}/2026-07/839da318-d963-435c-8709-35c5820c50a4/RY26_PACPUF_HH_2024_main_S.csv` },
  fac_pac_hospice: { file: "fac/pac_hospice.csv", url: `${CMS}/2026-07/11d13c2a-ceb3-4104-af58-5dea5ef2c28c/RY26_PACPUF_HOS_2024_main_S.csv` },
  fac_pac_irf: { file: "fac/pac_irf.csv", url: `${CMS}/2026-07/d3bebb14-00cf-4cee-b3c6-7e30e98fa251/RY26_PACPUF_IRF_2024_main_S.csv` },
  fac_pac_ltch: { file: "fac/pac_ltch.csv", url: `${CMS}/2026-07/84fa0758-0293-4732-8848-51788eb1d3b5/RY26_PACPUF_LTC_2024_main_S.csv` },
  // HRSA publishes one unversioned file, refreshed daily.
  fac_hrsa_sites: { file: "fac/hrsa_sites.csv", url: "https://data.hrsa.gov/DataDownload/DD_Files/Health_Center_Service_Delivery_and_LookAlike_Sites.csv" },

  // ---------- market structure and experts (payers, ACOs, Medicaid drugs, trials, grants) ----------
  // Medicaid State Drug Utilization Data: one file per year at https://data.medicaid.gov (dataset "State Drug Utilization Data <year>").
  sdud_2024: { file: "sdud_2024.csv", url: "https://download.medicaid.gov/data/sdud2024_updatedJuly2026.csv" },
  sdud_2025: { file: "sdud_2025.csv", url: "https://download.medicaid.gov/data/sdud2025_updatedjuly2026.csv" },
  // FDA NDC Directory (openFDA bulk download, refreshed daily): full product names and labelers for the NDCs in the Medicaid file.
  fda_ndc: {
    file: "fda_ndc.zip",
    url: "https://download.open.fda.gov/drug/ndc/drug-ndc-0001-of-0001.json.zip",
    extract: { member: "drug-ndc-*.json", to: "fda_ndc/ndc.json" },
  },
  partd_geo: {
    file: "partd_geo.csv",
    url: `${CMS}/2026-05/3e80b44e-5a87-4414-959a-b6a7c8c18720/MUP_DPR_RY26_P04_V10_DY24_Geo.csv`,
  },
  // Monthly Enrollment by Contract/Plan/State/County: the month is in the URL; the newest is listed at
  // https://www.cms.gov/data-research/statistics-trends-and-reports/medicare-advantagepart-d-contract-and-enrollment-data
  ma_cpsc: {
    file: "ma_cpsc.zip",
    url: "https://www.cms.gov/files/zip/monthly-enrollment-cpsc-november-2026.zip",
    extract: [
      { member: "*CPSC_Contract_Info_*.csv", to: "ma_cpsc/contract.csv" },
      { member: "*CPSC_Enrollment_Info_*.csv", to: "ma_cpsc/enrollment.csv" },
    ],
  },
  medicare_enrollment: {
    file: "medicare_enrollment.csv",
    url: `${CMS}/2026-11/8c142282-f324-449e-8002-cd9ee6fadc95/Medicare%20Monthly%20Enrollment%20Data_August%202026.csv`,
  },
  aco_orgs: {
    file: "aco_orgs.csv",
    url: `${CMS}/2026-04/358ddf60-c203-41ef-a0c6-a62a79f466ee/PY2026_Medicare_Shared_Savings_Program_Organizations.csv`,
  },
  aco_participants: {
    file: "aco_participants.csv",
    url: `${CMS}/2026-01/453bc69c-61a4-4030-8d03-e33895fd1cfd/PY2026_Medicare_Shared_Savings_Program_Participants.csv`,
  },
  aco_results: {
    file: "aco_results.csv",
    url: `${CMS}/2026-11/8e11a398-9cca-4159-8da1-47c8cfe2912d/PY_2025_PUF_suppressed_20261119.csv`,
  },
  partd_spending: { file: "partd_spending.csv", url: `${CMS}/2026-06/98218f98-166c-4723-8438-c344a4ef96a6/DSD_PTD_RY26_P04_V10_DY24_BGM.csv` },
  partb_spending: { file: "partb_spending.csv", url: `${CMS}/2026-06/6616fc91-eb70-404c-9f27-1448e47a3a73/DSD_PTB_RY26_P06_V10_DYT24_HCPCS-%20260602.csv` },
  medicaid_spending: { file: "medicaid_spending.csv", url: `${CMS}/2026-06/ae1c5e06-957d-42dd-b783-e7fe598c01c9/DSD_MCD_RY26_P06_V20_D24_BGM.csv` },
  // ---------- signals: dated events (pipeline/sql/signals.sql and the five tables it is built from) ----------
  // Refresh from https://data.cms.gov/data.json (newest distribution of each title). The pending lists are weekly.
  pending_physicians: { file: "signals/pending_physicians.csv", url: `${CMS}/2026-12/77921637-e7fa-4eed-955d-52176d2be236/PendingInitialLandTsPhysicians_20261203.csv` },
  pending_non_physicians: { file: "signals/pending_non_physicians.csv", url: `${CMS}/2026-12/bde4a34b-1b2a-4d15-8a68-9538eb032ef0/PendingInitialLandTsNonPhysicians_20261203.csv` },
  hospital_chow: {
    file: "signals/hospital_chow.csv",
    url: `${CMS}/2026-10/f94c78c7-c3b0-4935-bc54-a1f4126703c0/Hospital_CHOW_2026.09.29.csv`,
    utf8Copy: "signals/hospital_chow.utf8.csv",
  },
  hospital_chow_owners: {
    file: "signals/hospital_chow_owners.csv",
    url: `${CMS}/2026-10/6ef092b4-2cf8-4718-8df7-a9c13dbb7282/Hospital_CHOW_Owners_2026.09.29.csv`,
    utf8Copy: "signals/hospital_chow_owners.utf8.csv",
  },
  snf_chow: {
    file: "signals/snf_chow.csv",
    url: `${CMS}/2026-10/89166aa5-0fb8-49d6-bef5-f970876794b5/SNF_CHOW_2026.09.29.csv`,
    utf8Copy: "signals/snf_chow.utf8.csv",
  },
  snf_chow_owners: {
    file: "signals/snf_chow_owners.csv",
    url: `${CMS}/2026-10/69f567eb-9550-47c9-b8cb-4ffb346bf4b9/SNF_CHOW_Owners_2026.09.29.csv`,
    utf8Copy: "signals/snf_chow_owners.utf8.csv",
  },
  price_transparency: {
    file: "signals/price_transparency.csv",
    url: `${CMS}/2026-08/4ebda06b-a455-4187-8fa1-78d491b5c833/Hospital_Price_Transparency_Enforcement_Activities_and_Outcomes_July_2026.csv`,
    utf8Copy: "signals/price_transparency.utf8.csv",
  },
  hrrp: { file: "signals/hrrp.csv", url: `${PD}/a171bc36c488d3e0dc33ec63abb469a6_1770163617/FY_2026_Hospital_Readmissions_Reduction_Program_Hospital.csv`, userAgent: CURL },
  // IPPS final rule supplemental file: the payment reduction per hospital, which Care Compare does not carry.
  // Linked from https://www.cms.gov/medicare/payment/prospective-payment-systems/acute-inpatient-pps/fy-2026-ipps-final-rule-home-page
  hrrp_supplemental: {
    file: "signals/hrrp_supplemental.zip",
    url: "https://www.cms.gov/files/zip/fy2026-hospital-readmissions-reduction-program-supplemental-data-file.zip",
    extract: { member: "FR FY 2026.txt", to: "signals/hrrp_supplemental.txt" },
  },
  qpp_experience: { file: "signals/qpp_experience.csv", url: `${CMS}/2026-05/b86ecc53-1a18-44cb-b09b-b4a409583751/puf_output_file_output.csv` },
  // API sources: no file to download, so a script pages through the API (see `fetch` above).
  ctgov: {
    file: "ctgov_studies.ndjson",
    url: "https://clinicaltrials.gov/api/v2/studies",
    fetch: { script: "pipeline/fetch/ctgov.ts", outputs: ["ctgov/trials.ndjson", "ctgov/sites.ndjson", "ctgov/investigators.ndjson"] },
  },
  nih: {
    file: "nih_projects.ndjson",
    url: "https://api.reporter.nih.gov/v2/projects/search",
    fetch: { script: "pipeline/fetch/nih.ts" },
  },
  // ---------- clinician productivity, site of service, DME, opt-outs and labs ----------
  // Physician Fee Schedule Relative Value File: one release per quarter (A to D), listed at
  // https://www.cms.gov/medicare/payment/fee-schedules/physician/pfs-relative-value-files
  // The fee schedule YEAR MUST MATCH medicare_service's data year: provider_wrvus prices those volumes
  // with it, and codes are added, deleted and revalued every year (2025 deleted the telephone E/M codes
  // 99441-99443, 2026 deleted G6001-G6015 radiation delivery and cut work RVUs 2.5% for an
  // "efficiency adjustment"). Move this to the next year's final (D) release when the volumes move.
  pfs_rvu: {
    file: "pfs_rvu/rvu24d.zip",
    url: "https://www.cms.gov/files/zip/rvu24d.zip",
    extract: { member: "PPRRVU24_OCT.csv", to: "pfs_rvu/pprrvu24_oct.csv" },
    userAgent: CURL,
  },
  // ASC payment system addenda, quarterly: https://www.cms.gov/medicare/payment/prospective-payment-systems/ambulatory-surgical-center-asc/asc-payment-rates-addenda
  // AA = covered surgical procedures, DD1 = what each payment indicator means.
  asc_addenda: {
    file: "asc_addenda.zip",
    url: "https://www.cms.gov/files/zip/october-2026-asc-approved-hcpcs-code-payment-rates.zip",
    extract: [
      { member: "*ASC-AA.csv", to: "asc/addendum_aa.csv" },
      { member: "*ASC-DD1.csv", to: "asc/payment_indicators.csv" },
    ],
    userAgent: CURL,
  },
  // Medicare Durable Medical Equipment, Devices & Supplies, 2024 (four files of one release).
  dme_referrers: { file: "dme/referrers.csv", url: `${CMS}/2026-07/7e06e29c-c987-4d28-b0ab-5534b20d9490/mup_dme_ry26_p05_v10_dy24_rfrr.csv`, userAgent: CURL },
  dme_referrer_services: { file: "dme/referrer_services.csv", url: `${CMS}/2026-07/1ae6eac7-c8a5-4f1c-a82e-617f4bb65a5f/mup_dme_ry26_p05_v10_dy24_rfrhpr.csv`, userAgent: CURL },
  dme_suppliers: { file: "dme/suppliers.csv", url: `${CMS}/2026-07/037d1a55-7ae6-4500-9a6c-f86603705cdd/mup_dme_ry26_p05_v10_dy24_supr.csv`, userAgent: CURL },
  dme_supplier_services: { file: "dme/supplier_services.csv", url: `${CMS}/2026-07/9213e585-a53b-4728-bd47-5713c80ab2ba/mup_dme_ry26_p05_v10_dy24_suphpr.csv`, userAgent: CURL },
  // Care Compare directory of DMEPOS supplier locations (products, specialties, addresses).
  dme_supplier_locations: { file: "dme/supplier_locations.csv", url: `${PDC}/3b76abb9b6f610373563b5ef08bb0d81_1796516125/Medical-Equipment-Suppliers.csv`, userAgent: CURL },
  // Care Compare Doctors and Clinicians: National Downloadable File (clinician x practice location) and Utilization Data.
  dac_ndf: { file: "dac/national_downloadable_file.csv", url: `${PDC}/52c3f098d7e56028a298fd297cb0b38d_1793398546/DAC_NationalDownloadableFile.csv`, userAgent: CURL },
  dac_utilization: { file: "dac/utilization.csv", url: `${PDC}/72eedb23fcbe1ef3666f89db01b85e1d_1790972134/Utilization.csv`, userAgent: CURL },
  optouts: { file: "optouts.csv", url: `${CMS}/2026-11/e9d0f061-f56c-4f99-8286-868b913d5e68/Opt_Out_List_October2026.csv`, userAgent: CURL },
  // Provider of Services, clinical laboratories (CLIA), quarterly.
  clia_labs: { file: "clia_labs.csv", url: `${CMS}/2026-10/fb46beda-9e19-4141-882e-7da5fd35b6da/Clia_Data.Q3_2026.csv`, userAgent: CURL },

  // ---------- risk, compliance and staffing events ----------
  // Care Compare nursing home enforcement files (same monthly release as fac_nh_provider_info).
  risk_nh_penalties: { file: "risk/nh_penalties.csv", url: `${PDC}/e071fabe5c22f8600fadb0e056f998b9_1795025715/NH_Penalties_Nov2026.csv`, userAgent: CURL },
  risk_nh_health_citations: { file: "risk/nh_health_citations.csv", url: `${PDC}/605fbe37c48be0436ffe91deb5749b69_1795025712/NH_HealthCitations_Nov2026.csv`, userAgent: CURL },
  risk_nh_fire_citations: { file: "risk/nh_fire_safety_citations.csv", url: `${PDC}/0001411ef4695994d165b35117cd14c3_1795025711/NH_FireSafetyCitations_Nov2026.csv`, userAgent: CURL },
  risk_nh_survey_dates: { file: "risk/nh_survey_dates.csv", url: `${PDC}/aaebfd54e949dcca32d38317ef20a416_1795025723/NH_SurveyDates_Nov2026.csv`, userAgent: CURL },
  risk_nh_survey_summary: { file: "risk/nh_survey_summary.csv", url: `${PDC}/1c5bfba52ebfccc415e23281b158cd86_1795025717/NH_SurveySummary_Nov2026.csv`, userAgent: CURL },
  risk_nh_chain_performance: { file: "risk/nh_chain_performance.csv", url: `${CMS}/2026-10/e5f64b7f-5d6e-4aac-83b4-1f810602bd97/Chain_Performance_20261111.csv` },
  // Payroll Based Journal, Daily Nurse and Non-Nurse Staffing: one file per calendar quarter (~1.3M facility-days each).
  // The four newest. When CMS publishes a quarter, add it here, to nursing_home_staffing's `raw` and to its SQL.
  risk_pbj_nurse_2025q3: { file: "risk/pbj_nurse_2025q3.csv", url: `${CMS}/2026-01/13db0b58-0df6-4288-8567-fc2a4f6ba415/PBJ_dailynursestaffing_CY2025Q3.csv` },
  risk_pbj_nurse_2025q4: { file: "risk/pbj_nurse_2025q4.csv", url: `${CMS}/2026-04/8f85c7d4-a1f6-4b36-ad20-17abc8aa57d2/PBJ_dailynursestaffing_CY2025Q4.csv` },
  risk_pbj_nurse_2026q1: { file: "risk/pbj_nurse_2026q1.csv", url: `${CMS}/2026-06/5c2f045b-7246-457a-9fac-c7fb92f7c352/PBJ_dailynursestaffing_CY2026Q1.csv` },
  risk_pbj_nurse_2026q2: { file: "risk/pbj_nurse_2026q2.csv", url: `${CMS}/2026-10/80764db3-e543-4584-8d8b-a0bba30e703b/PBJ_dailynursestaffing_CY2026Q2.csv` },
  risk_pbj_nonnurse_2025q3: { file: "risk/pbj_nonnurse_2025q3.csv", url: `${CMS}/2026-01/60dc7727-15d5-4425-b269-c0b4297560fd/PBJ_dailyNonnurseStaffing_CY2025Q3.csv`, userAgent: CURL },
  risk_pbj_nonnurse_2025q4: { file: "risk/pbj_nonnurse_2025q4.csv", url: `${CMS}/2026-04/2d661ddb-459f-48bd-b459-0a3930f66a0a/PBJ_dailyNonnurseStaffing_CY2025Q4.csv`, userAgent: CURL },
  risk_pbj_nonnurse_2026q1: { file: "risk/pbj_nonnurse_2026q1.csv", url: `${CMS}/2026-06/461a86ca-7644-461c-b876-2f1854b3a6ce/PBJ_dailyNonnurseStaffing_CY2026Q1.csv`, userAgent: CURL },
  risk_pbj_nonnurse_2026q2: { file: "risk/pbj_nonnurse_2026q2.csv", url: `${CMS}/2026-10/1fd8a976-7f8d-4f91-95fd-5873afaf09e3/PBJ_dailyNonnurseStaffing_CY2026Q2.csv`, userAgent: CURL },
  // HHS OIG List of Excluded Individuals/Entities: one unversioned file, replaced monthly.
  risk_leie: { file: "risk/leie.csv", url: "https://oig.hhs.gov/exclusions/downloadables/UPDATED.csv", userAgent: "data-pipeline/1.0" },
  risk_medicare_revocations: { file: "risk/medicare_revocations.csv", url: `${CMS}/2026-10/0ee8db18-c7de-4fd8-8401-31cd61f821b1/Revocation_Extract_2026.10.21.csv` },
  // HHS OCR breach portal: there is no file URL. The script uses the portal's own "Export as CSV" on both of its
  // tabs (under investigation, archive) and writes them as one file with the tab as the first column.
  risk_ocr_breaches: {
    file: "risk/ocr_breaches.csv",
    url: "https://ocrportal.hhs.gov/ocr/breach/breach_report.jsf",
    fetch: { script: "pipeline/fetch/ocr-breaches.ts" },
  },
  // DOL OFLC LCA disclosure data: four quarterly workbooks per fiscal year (about 350 MB together). The script
  // keeps the rows of health care employers (NAICS 62) and the columns we use, then deletes the workbooks.
  risk_h1b_lca: {
    file: "risk/h1b_lca_fy2026_naics62.csv",
    url: "https://www.dol.gov/agencies/eta/foreign-labor/performance",
    fetch: { script: "pipeline/fetch/h1b-lca.ts" },
  },
  // IRS Form 990 e-file, nonprofit hospitals (Schedule H filers), parsed by the Philanthropia 990 pipeline.
  irs990_hospitals: {
    file: "irs990/hospital_990.parquet",
    url: "https://www.irs.gov/charities-non-profits/form-990-series-downloads",
    fetch: {
      script: "pipeline/fetch/irs990-hospitals.ts",
      outputs: ["irs990/hospital_990_facilities.parquet", "irs990/hospital_990_bonds.parquet", "irs990/hospital_990_people.parquet", "irs990/hospital_990_filings.parquet"],
    },
  },
  // ---------- batch 6: HRSA shortage areas, CDC PLACES, Census ACS & ZCTA crosswalk, FDA devices & drug shortages ----------
  hrsa_hpsa_pc: { file: "hrsa/hpsa_pc.csv", url: "https://data.hrsa.gov/DataDownload/DD_Files/BCD_HPSA_FCT_DET_PC.csv", userAgent: CURL },
  hrsa_hpsa_mh: { file: "hrsa/hpsa_mh.csv", url: "https://data.hrsa.gov/DataDownload/DD_Files/BCD_HPSA_FCT_DET_MH.csv", userAgent: CURL },
  hrsa_hpsa_dh: { file: "hrsa/hpsa_dh.csv", url: "https://data.hrsa.gov/DataDownload/DD_Files/BCD_HPSA_FCT_DET_DH.csv", userAgent: CURL },
  hrsa_mua: { file: "hrsa/mua.csv", url: "https://data.hrsa.gov/DataDownload/DD_Files/MUA_DET.csv", userAgent: CURL },
  cdc_places_county: { file: "cdc/places_county_2025.csv", url: "https://data.cdc.gov/api/views/i46a-9kgh/rows.csv?accessType=DOWNLOAD", userAgent: CURL },
  cdc_places_zcta: { file: "cdc/places_zcta_2025.csv", url: "https://data.cdc.gov/api/views/kee5-23sr/rows.csv?accessType=DOWNLOAD", userAgent: CURL },
  census_acs_2024: {
    file: "census/acs_2024_5yr_county.csv",
    url: "https://www2.census.gov/programs-surveys/acs/summary_file/2024/table-based-SF/data/5YRData/",
    fetch: { script: "pipeline/fetch/census-acs.ts", outputs: ["census/acs_2024_5yr_zcta.csv"] },
  },
  census_zcta_county: {
    file: "census/zcta_county_2020.txt",
    url: "https://www2.census.gov/geo/docs/maps-data/data/rel2020/zcta520/tab20_zcta520_county20_natl.txt",
    userAgent: CURL,
  },
  // Connecticut replaced its 8 counties with 9 planning regions in 2022 (ACS 2024 and PLACES 2025 use them).
  // ZCTA-to-town shares plus the Census town-to-region file give each 2020 ZCTA × county pair its region.
  census_zcta_cousub: {
    file: "census/zcta_cousub_2020.txt",
    url: "https://www2.census.gov/geo/docs/maps-data/data/rel2020/zcta520/tab20_zcta520_cousub20_natl.txt",
    userAgent: CURL,
  },
  census_ct_regions: {
    file: "census/ct_cou_to_cousub_crosswalk.txt",
    url: "https://www2.census.gov/geo/docs/reference/ct_change/ct_cou_to_cousub_crosswalk.txt",
    userAgent: CURL,
  },
  openfda_registrations: {
    file: "fda/device_registrations.v2.ndjson",
    url: "https://download.open.fda.gov/device/registrationlisting/device-registrationlisting-0001-of-0002.json.zip",
    fetch: { script: "pipeline/fetch/openfda-batch6.ts" },
  },
  openfda_batch6: {
    file: "fda/device_510k.ndjson",
    url: "https://api.fda.gov/download.json",
    fetch: {
      script: "pipeline/fetch/openfda-batch6.ts",
      outputs: ["fda/device_recalls.ndjson", "fda/device_enforcement.ndjson", "fda/drug_shortages.ndjson"],
    },
  },
};

// Optional source overrides. The URLs above are the original pins.
export type RefreshPin = { url: string; released?: string; period?: string; originalPeriod?: string };
export const REFRESH_PINS: Record<string, RefreshPin> = /* refresh pins */ {
  "cdc_places_county": { "url": "https://data.cdc.gov/api/v3/views/i46a-9kgh/export.csv" },
  "cdc_places_zcta": { "url": "https://data.cdc.gov/api/v3/views/kee5-23sr/export.csv" },
  "facility_affiliation": {
    "url": "https://data.cms.gov/provider-data/sites/default/files/resources/b7c4080ae144663e43353a9c35cd3f53_1796422520/Facility_Affiliation.csv",
    "released": "2026-12-04"
  },
  "care_complications": {
    "url": "https://data.cms.gov/provider-data/sites/default/files/resources/6af7c44d77436e5a1caac3ce39a83fe9_1795241115/Complications_and_Deaths-Hospital.csv",
    "released": "2026-11-20"
  },
  "fac_irf_general": {
    "url": "https://data.cms.gov/provider-data/sites/default/files/resources/9b13a003d88aca5f2c59cfe50308291a_1796076318/Inpatient_Rehabilitation_Facility-General_Information_Dec2026.csv",
    "released": "2026-11-09"
  },
  "fac_irf_provider_data": {
    "url": "https://data.cms.gov/provider-data/sites/default/files/resources/9dddeeedd71155436ba7b94be6400014_1796076319/Inpatient_Rehabilitation_Facility-Provider_Data_Dec2026.csv",
    "released": "2026-11-09"
  },
  "fac_ltch_general": {
    "url": "https://data.cms.gov/provider-data/sites/default/files/resources/b6524c8e602105a3b1a94b21f01cac91_1796076323/Long-Term_Care_Hospital-General_Information_Dec2026.csv",
    "released": "2026-11-09"
  },
  "fac_ltch_provider_data": {
    "url": "https://data.cms.gov/provider-data/sites/default/files/resources/66ff9a21c3865eb52b08ea5815f29f39_1796076323/Long-Term_Care_Hospital-Provider_Data_Dec2026.csv",
    "released": "2026-11-09"
  },
  "pending_physicians": {
    "url": "https://data.cms.gov/sites/default/files/2026-12/b3c1b3b0-360e-4432-ae59-9ebe9713de38/PendingInitialLandTsPhysicians_20261210.csv",
    "released": "2026-12-11",
    "period": "2026-12-05",
    "originalPeriod": "2026-11-28"
  },
  "pending_non_physicians": {
    "url": "https://data.cms.gov/sites/default/files/2026-12/0e1861d3-6ee5-49de-adc3-52bfe6ae18c3/PendingInitialLandTsNonPhysicians_20261210.csv",
    "released": "2026-12-11",
    "period": "2026-12-05",
    "originalPeriod": "2026-11-28"
  },
  "dme_supplier_locations": {
    "url": "https://data.cms.gov/provider-data/sites/default/files/resources/3b76abb9b6f610373563b5ef08bb0d81_1797120947/Medical-Equipment-Suppliers.csv",
    "released": "2026-12-13"
  },
  "dac_ndf": {
    "url": "https://data.cms.gov/provider-data/sites/default/files/resources/52c3f098d7e56028a298fd297cb0b38d_1796422519/DAC_NationalDownloadableFile.csv",
    "released": "2026-12-04"
  },
  "risk_nh_chain_performance": {
    "url": "https://data.cms.gov/sites/default/files/2026-11/8e2096f7-e02e-493b-b206-4bb5fe918f85/Chain_Performance_20261209.csv",
    "released": "2026-12-09",
    "period": "2026-11-30",
    "originalPeriod": "2026-10-31"
  }
} /* end refresh pins */;
export const ORIGINAL_RAW_URLS = Object.fromEntries(Object.entries(RAW).map(([key, raw]) => [key, raw.url]));

const d = (x: Dataset) => x;

/** Load order: small and core first, so the product is usable while the big files load. */
export const DATASETS: Dataset[] = [
  d({
    table: "hospitals",
    title: "Hospital Enrollments + Hospital Provider Cost Report + Hospital All Owners",
    publisher: "CMS",
    url: RAW.hospital_enrollments.url,
    version: "enrollments 2026-11-12, cost report FY2024 final, owners 2026-11-12",
    dataYear: 2024,
    raw: ["hospital_enrollments", "hospital_cost_report", "hospital_owners"],
  }),
  d({
    table: "hospital_owners",
    title: "Hospital All Owners",
    publisher: "CMS",
    url: RAW.hospital_owners.url,
    version: "2026-11-12",
    dataYear: 2026,
    raw: ["hospital_enrollments", "hospital_owners"],
  }),
  d({
    table: "medicare_provider",
    title: "Medicare Physician & Other Practitioners, by Provider",
    publisher: "CMS",
    url: RAW.medicare_provider.url,
    version: "R26 P05 V10",
    dataYear: 2024,
    raw: ["medicare_provider"],
    bulk: true,
    sort: "state, provider_type",
  }),
  d({
    table: "rollup_specialty_state",
    title: "Rollup: Medicare activity by specialty and state",
    publisher: "Openpipe Health (derived from CMS)",
    url: RAW.medicare_provider.url,
    version: "R26 P05 V10",
    dataYear: 2024,
    raw: [],
    after: ["medicare_provider"],
  }),
  d({
    table: "hcpcs",
    title: "HCPCS codes seen in Medicare Physician & Other Practitioners",
    publisher: "CMS",
    url: RAW.medicare_service.url,
    version: "R26 P05 V10",
    dataYear: 2024,
    raw: ["medicare_service"],
  }),
  d({
    table: "medicare_service",
    title: "Medicare Physician & Other Practitioners, by Provider and Service",
    publisher: "CMS",
    url: RAW.medicare_service.url,
    version: "R26 P05 V10",
    dataYear: 2024,
    raw: ["medicare_service"],
    bulk: true,
    sort: "hcpcs_code, state",
  }),
  d({
    table: "rollup_hcpcs_state",
    title: "Rollup: procedure volume by HCPCS code and state",
    publisher: "Openpipe Health (derived from CMS)",
    url: RAW.medicare_service.url,
    version: "R26 P05 V10",
    dataYear: 2024,
    raw: [],
    after: ["medicare_service"],
  }),
  d({
    table: "groups",
    title: "Revalidation Reassignment List (group practices)",
    publisher: "CMS",
    url: RAW.reassignment.url,
    version: "December 2026 reference period (posted in November)",
    dataYear: 2026,
    raw: ["reassignment"],
  }),
  d({
    table: "group_members",
    title: "Revalidation Reassignment List (clinician to group links)",
    publisher: "CMS",
    url: RAW.reassignment.url,
    version: "December 2026 reference period (posted in November)",
    dataYear: 2026,
    raw: ["reassignment"],
    bulk: true,
    sort: "group_pac_id",
  }),
  d({
    table: "partd_provider",
    title: "Medicare Part D Prescribers, by Provider",
    publisher: "CMS",
    url: RAW.partd_provider.url,
    version: "RY26 P04 V20",
    dataYear: 2024,
    raw: ["partd_provider"],
    bulk: true,
    sort: "state, specialty",
  }),
  d({
    table: "open_payments",
    title: "Open Payments, general payments (aggregated to clinician × company)",
    publisher: "CMS",
    url: RAW.open_payments.url,
    version: "PGYR2024 P01232026",
    dataYear: 2024,
    raw: ["open_payments"],
    bulk: true,
    sort: "company",
  }),
  d({
    table: "providers",
    title: "NPPES NPI Registry, monthly file",
    publisher: "CMS / NUCC",
    url: RAW.nppes.url,
    version: "November 2026 V2, NUCC taxonomy 26.1",
    dataYear: 2026,
    raw: ["nppes", "nucc"],
    bulk: true,
    sort: "state, specialty",
  }),
  ...[
    ["npi_registry", "NPPES active and deactivated NPIs with registry dates"],
    ["nppes_locations", "NPPES secondary practice locations"],
    ["organization_aliases", "NPPES other organization names"],
    ["provider_endpoints", "NPPES electronic endpoints and affiliations"],
  ].map(([table, title]) => d({
    table, title, publisher: "CMS", url: RAW.nppes.url, version: "November 2026 V2",
    dataYear: 2026, raw: ["nppes"], gold: false, sort: "npi",
  })),
  d({
    table: "partd_drug",
    title: "Medicare Part D Prescribers, by Provider and Drug",
    publisher: "CMS",
    url: RAW.partd_drug.url,
    version: "RY26 P04 V10",
    dataYear: 2024,
    raw: ["partd_drug"],
    gold: false,
    sort: "generic_name, state",
    // The provider profile reads one NPI: in generic_name order that scans all 28M rows (~0.8 CPU-s
    // a lookup over Object Storage); in npi order DuckDB reads one 100k-row group (~40 ms).
    layouts: [{ name: "npi", sort: "npi" }],
  }),
  // ----- hospital and clinician account intelligence -----
  d({
    table: "hospital_measures",
    title: "Care Compare hospital measures: mortality, safety, readmissions, infections, timely care, patient survey, spending",
    publisher: "CMS",
    url: "https://data.cms.gov/provider-data/topics/hospitals",
    version: "Care Compare release 2026-11-12 (files modified 2026-10-19 to 2026-10-29)",
    dataYear: 2025,
    raw: ["care_hcahps", "care_complications", "care_infections", "care_unplanned", "care_timely", "care_spending"],
    sort: "measure_id, ccn",
  }),
  d({
    table: "hospital_quality",
    title: "Care Compare: Hospital General Information + HCAHPS summary + headline outcome measures",
    publisher: "CMS",
    url: RAW.care_general.url,
    version: "Care Compare release 2026-11-12 (files modified 2026-10-19 to 2026-10-29)",
    dataYear: 2025,
    raw: ["care_general", "care_hcahps", "care_timely"],
    after: ["hospital_measures"],
  }),
  d({
    table: "hospital_ehr_products",
    title: "Certified Health IT Reported by Hospitals for Promoting Interoperability (CMS attestations joined to ONC CHPL)",
    publisher: "ASTP/ONC (from CMS Promoting Interoperability + CHPL)",
    url: RAW.onc_pi_chpl.url,
    version: "updated January 2026, program years 2023-2024",
    dataYear: 2024,
    raw: ["onc_pi_chpl"],
    sort: "ccn, year",
  }),
  d({
    table: "hospital_ehr",
    title: "Primary EHR per hospital (derived from Certified Health IT Reported by Hospitals for Promoting Interoperability)",
    publisher: "Openpipe Health (derived from ASTP/ONC and CMS)",
    url: RAW.onc_pi_chpl.url,
    version: "updated January 2026, program years 2023-2024",
    dataYear: 2024,
    raw: [],
    after: ["hospital_ehr_products"],
  }),
  d({
    table: "hospital_systems",
    title: "Health system (chain home office) per hospital, from Medicare cost reports (HCRIS form 2552-10, worksheet S-2)",
    publisher: "CMS",
    url: RAW.hcris_alpha.url,
    version: "HCRIS HOSP10 FY2024, file of 2026-10-02",
    dataYear: 2024,
    raw: ["hcris_alpha"],
  }),
  d({
    table: "hospital_drgs",
    title: "Medicare Inpatient Hospitals, by Provider and Service (MS-DRG)",
    publisher: "CMS",
    url: RAW.inpatient_drg.url,
    version: "RY26 P03 V10",
    dataYear: 2024,
    raw: ["inpatient_drg"],
    sort: "drg_code, ccn",
  }),
  // ----- hospital and facility financials -----
  d({
    table: "hospital_financials",
    title: "Hospital Provider Cost Report, fiscal years 2020 to 2024",
    publisher: "CMS",
    url: RAW.hospital_cost_report.url,
    version: "FY2020 to FY2024 final files, modified 2026-09-30 and 2026-10-05",
    dataYear: 2024,
    raw: ["hcr_2020", "hcr_2021", "hcr_2022", "hcr_2023", "hospital_cost_report"],
    sort: "ccn, fiscal_year",
  }),
  d({
    table: "snf_financials",
    title: "Skilled Nursing Facility Cost Report, fiscal years 2020 to 2024",
    publisher: "CMS",
    url: RAW.snf_cost_2024.url,
    version: "FY2020 to FY2024 final files, modified 2026-10-05",
    dataYear: 2024,
    raw: ["snf_cost_2020", "snf_cost_2021", "snf_cost_2022", "snf_cost_2023", "snf_cost_2024"],
    sort: "facility_id, fiscal_year",
  }),
  d({
    table: "hha_financials",
    title: "Home Health Agency Cost Report, fiscal years 2020 to 2024",
    publisher: "CMS",
    url: RAW.hha_cost_2024.url,
    version: "FY2020 to FY2024 files, modified 2026-09-30 and 2026-10-05",
    dataYear: 2024,
    raw: ["hha_cost_2020", "hha_cost_2021", "hha_cost_2022", "hha_cost_2023", "hha_cost_2024"],
    sort: "facility_id, fiscal_year",
  }),
  d({
    table: "hospital_ipps",
    title: "IPPS Impact File: case mix index, wage index, teaching and disproportionate-share adjustments per hospital",
    publisher: "CMS",
    url: RAW.ipps_impact.url,
    version: "FY 2027 final rule, correction notice of September 2026",
    dataYear: 2027,
    raw: ["ipps_impact"],
  }),
  d({
    table: "hospital_adjustments",
    title: "Hospital-Acquired Condition Reduction Program + Hospital Value-Based Purchasing (Total Performance Score and IPPS Table 16B adjustment factors)",
    publisher: "CMS",
    url: RAW.hac_fy2026.url,
    version: "HAC FY2026, VBP scores FY2026 (Care Compare release 2026-11-12), VBP factors FY2026 and FY2027 (Table 16B)",
    dataYear: 2026,
    raw: ["hac_fy2026", "hvbp_tps", "vbp_factors_fy2026", "vbp_factors_fy2027"],
    sort: "ccn, program, fiscal_year",
  }),
  d({
    table: "hospital_service_area",
    title: "Hospital Service Area: Medicare inpatient discharges by hospital and patient ZIP code",
    publisher: "CMS",
    url: RAW.hospital_service_area.url,
    version: "calendar year 2025, file of 2026-06",
    dataYear: 2025,
    raw: ["hospital_service_area"],
    sort: "ccn, zip_rank",
  }),
  d({
    table: "hospital_apcs",
    title: "Medicare Outpatient Hospitals, by Provider and Service (comprehensive APC)",
    publisher: "CMS",
    url: RAW.outpatient_apc.url,
    version: "RY26 P04 V10",
    dataYear: 2024,
    raw: ["outpatient_apc"],
    sort: "apc_code, ccn",
  }),
  d({
    table: "clinician_facilities",
    title: "Doctors and Clinicians: Facility Affiliation Data",
    publisher: "CMS",
    url: RAW.facility_affiliation.url,
    version: "release 2026-11-12 (file modified 2026-10-30)",
    dataYear: 2026,
    raw: ["facility_affiliation"],
    bulk: true,
    sort: "ccn, npi",
  }),
  // ---------- non-hospital facilities ----------
  // Order matters: facilities reads facility_owners.parquet (and medicare_provider, hospitals); the detail tables read facilities.parquet.
  d({
    table: "facility_owners",
    title: "SNF, HHA, Hospice, FQHC and RHC All Owners + Nursing Home Ownership and Florida ASC disclosures",
    publisher: "CMS / Florida AHCA",
    url: RAW.fac_snf_owners.url,
    version: "SNF owners 2026-11-12; HHA, hospice, FQHC, RHC owners 2026-09-29; nursing home ownership Nov 2026, Florida ASC profiles",
    dataYear: 2026,
    raw: [
      "florida_asc", "fac_snf_owners", "fac_snf_enrollments", "fac_hha_owners", "fac_hha_enrollments", "fac_hospice_owners", "fac_hospice_enrollments",
      "fac_fqhc_owners", "fac_fqhc_enrollments", "fac_rhc_owners", "fac_rhc_enrollments", "fac_nh_ownership", "fac_nh_provider_info", "fac_pos_iqies",
    ],
    sort: "facility_id",
  }),
  d({
    table: "facilities",
    title: "Provider of Services (iQIES) + Care Compare facility listings + PECOS enrollments + Post-Acute Care Utilization + HRSA Health Center Sites",
    publisher: "CMS / HRSA",
    url: RAW.fac_pos_iqies.url,
    version: "POS iQIES Q3 2026; Care Compare Sep-Nov 2026; PECOS 2026-09-29 and 2026-11-12; PAC utilization RY26 (2024); HRSA sites 2026-12-04",
    dataYear: 2026,
    raw: [
      "fac_pos_iqies", "fac_nh_provider_info", "fac_hh_provider", "fac_hospice_general", "fac_hospice_provider", "fac_hospice_cahps",
      "fac_dialysis_facility", "fac_asc_facility", "fac_irf_general", "fac_ltch_general",
      "fac_snf_enrollments", "fac_hha_enrollments", "fac_hospice_enrollments", "fac_fqhc_enrollments", "fac_rhc_enrollments",
      "fac_pac_snf", "fac_pac_hh", "fac_pac_hospice", "fac_pac_irf", "fac_pac_ltch", "fac_hrsa_sites",
    ],
    after: ["facility_owners", "medicare_provider", "hospitals"],
    sort: "facility_type, state, city",
  }),
  d({
    table: "nursing_homes",
    title: "Nursing homes: Provider Information",
    publisher: "CMS",
    url: RAW.fac_nh_provider_info.url,
    version: "Nov 2026 (processed 2026-11-01)",
    dataYear: 2026,
    raw: ["fac_nh_provider_info"],
    after: ["facilities"],
  }),
  d({
    table: "home_health_agencies",
    title: "Home Health Care Agencies",
    publisher: "CMS",
    url: RAW.fac_hh_provider.url,
    version: "Oct 2026",
    dataYear: 2026,
    raw: ["fac_hh_provider"],
    after: ["facilities"],
  }),
  d({
    table: "hospices",
    title: "Hospice - Provider Data + Provider CAHPS Hospice Survey Data",
    publisher: "CMS",
    url: RAW.fac_hospice_provider.url,
    version: "Nov 2026",
    dataYear: 2026,
    raw: ["fac_hospice_general", "fac_hospice_provider", "fac_hospice_cahps"],
    after: ["facilities"],
  }),
  d({
    table: "dialysis_facilities",
    title: "Dialysis Facility - Listing by Facility",
    publisher: "CMS",
    url: RAW.fac_dialysis_facility.url,
    version: "Oct 2026",
    dataYear: 2026,
    raw: ["fac_dialysis_facility"],
    after: ["facilities"],
  }),
  d({
    table: "surgery_centers",
    title: "Provider of Services File - iQIES (ambulatory surgical centers)",
    publisher: "CMS",
    url: RAW.fac_pos_iqies.url,
    version: "Q3 2026 (processed 2026-10-01)",
    dataYear: 2026,
    raw: ["fac_pos_iqies"],
    after: ["facilities"],
  }),
  d({
    table: "health_center_sites",
    title: "Health Center Service Delivery and Look-Alike Sites",
    publisher: "HRSA",
    url: RAW.fac_hrsa_sites.url,
    version: "2026-12-04",
    dataYear: 2026,
    raw: ["fac_hrsa_sites"],
    after: ["facilities"],
  }),
  // ---------- market structure and experts ----------
  // Order matters inside this block: rollups read the Parquet of the table before them, and the
  // name-matched tables read providers, groups and partd_drug, which are loaded above.
  d({
    table: "rollup_drug_state",
    title: "Rollup: Medicare Part D volume by drug and state (prescriber file + CMS state totals)",
    publisher: "Openpipe Health (derived from CMS)",
    url: RAW.partd_geo.url,
    version: "RY26 P04 V10",
    dataYear: 2024,
    raw: ["partd_geo", "medicare_enrollment"],
    after: ["partd_drug"],
    sort: "brand_name, state",
  }),
  d({
    table: "medicaid_drug_state",
    title: "Medicaid State Drug Utilization Data, with FDA NDC Directory names",
    publisher: "CMS (Medicaid.gov) / FDA",
    url: "https://data.medicaid.gov/datasets?theme%5B0%5D=State%20Drug%20Utilization",
    version: "SDUD 2024 and 2025, both updated July 2026; FDA NDC Directory 2026-12-04",
    dataYear: 2025,
    raw: ["sdud_2024", "sdud_2025", "fda_ndc"],
    after: ["partd_drug"],
    gold: false,
    sort: "brand_name, state, year, quarter",
  }),
  d({
    table: "rollup_medicaid_drug_state",
    title: "Rollup: Medicaid drug volume by drug, state and year",
    publisher: "Openpipe Health (derived from CMS)",
    url: "https://data.medicaid.gov/datasets?theme%5B0%5D=State%20Drug%20Utilization",
    version: "SDUD 2024 and 2025, both updated July 2026",
    dataYear: 2025,
    raw: [],
    after: ["medicaid_drug_state"],
    sort: "brand_name, state",
  }),
  d({
    table: "ma_plans",
    title: "Medicare Advantage / Part D Monthly Enrollment by Contract/Plan/State/County: contract and plan directory",
    publisher: "CMS",
    url: RAW.ma_cpsc.url,
    version: "November 2026",
    dataYear: 2026,
    raw: ["ma_cpsc"],
  }),
  d({
    table: "ma_enrollment_county",
    title: "Medicare Advantage / Part D Monthly Enrollment by Contract/Plan/State/County",
    publisher: "CMS",
    url: RAW.ma_cpsc.url,
    version: "November 2026",
    dataYear: 2026,
    raw: ["ma_cpsc"],
    bulk: true,
    sort: "state, county_fips",
  }),
  d({
    table: "ma_enrollment_state",
    title: "Rollup: Medicare private-plan enrollment by state and parent organization",
    publisher: "Openpipe Health (derived from CMS)",
    url: RAW.ma_cpsc.url,
    version: "November 2026",
    dataYear: 2026,
    raw: [],
    after: ["ma_plans", "ma_enrollment_county"],
  }),
  d({
    table: "medicare_enrollment_state",
    title: "Medicare Monthly Enrollment, by state",
    publisher: "CMS",
    url: RAW.medicare_enrollment.url,
    version: "August 2026 (released 2026-11)",
    dataYear: 2026,
    raw: ["medicare_enrollment"],
  }),
  d({
    table: "medicare_enrollment_county",
    title: "Medicare Monthly Enrollment, by county",
    publisher: "CMS",
    url: RAW.medicare_enrollment.url,
    version: "August 2026 (released 2026-11)",
    dataYear: 2026,
    raw: ["medicare_enrollment"],
    sort: "state, county_fips, year",
  }),
  d({
    table: "acos",
    title: "Medicare Shared Savings Program: Accountable Care Organizations + Performance Year Financial and Quality Results",
    publisher: "CMS",
    url: RAW.aco_orgs.url,
    version: "organizations PY2026 (2026-04), results PY2025 (2026-11-19)",
    dataYear: 2026,
    raw: ["aco_orgs", "aco_results", "aco_participants"],
  }),
  d({
    table: "aco_participants",
    title: "Medicare Shared Savings Program: Accountable Care Organization Participants",
    publisher: "CMS",
    url: RAW.aco_participants.url,
    version: "PY2026 (2026-01)",
    dataYear: 2026,
    raw: ["aco_participants"],
    after: ["groups"],
  }),
  d({
    table: "trials",
    title: "ClinicalTrials.gov: interventional studies with a US site",
    publisher: "National Library of Medicine (NIH)",
    url: RAW.ctgov.url,
    version: "API v2, downloaded 2026-12-05",
    dataYear: 2026,
    raw: ["ctgov"],
  }),
  d({
    table: "trial_sites",
    title: "ClinicalTrials.gov: US sites of interventional studies",
    publisher: "National Library of Medicine (NIH)",
    url: RAW.ctgov.url,
    version: "API v2, downloaded 2026-12-05",
    dataYear: 2026,
    raw: ["ctgov"],
    bulk: true,
    sort: "state, city",
  }),
  d({
    table: "trial_investigators",
    title: "ClinicalTrials.gov: study officials and site investigators, linked to NPI where the name is unambiguous",
    publisher: "National Library of Medicine (NIH); NPI link by Openpipe Health",
    url: RAW.ctgov.url,
    version: "API v2, downloaded 2026-12-05",
    dataYear: 2026,
    raw: ["ctgov"],
    after: ["providers"],
  }),
  d({
    table: "nih_grants",
    title: "NIH RePORTER: funded projects and principal investigators, linked to NPI where the name is unambiguous",
    publisher: "National Institutes of Health; NPI link by Openpipe Health",
    url: RAW.nih.url,
    version: "API v2, fiscal years 2024-2026, downloaded 2026-12-05",
    dataYear: 2026,
    raw: ["nih"],
    after: ["providers"],
  }),
  d({
    table: "drug_spending",
    title: "Medicare Part D, Medicare Part B and Medicaid Spending by Drug",
    publisher: "CMS",
    url: RAW.partd_spending.url,
    version: "RY26 (Part D P04 V10, Part B P06 V10, Medicaid P06 V20)",
    dataYear: 2024,
    raw: ["partd_spending", "partb_spending", "medicaid_spending"],
  }),
  // ---------- clinician productivity, site of service, DME, opt-outs and labs ----------
  // Order matters: provider_wrvus reads hcpcs_rvus, asc_procedures, medicare_service and medicare_provider;
  // the two rollups read provider_wrvus and asc_procedures.
  d({
    table: "org_officials",
    title: "NPPES NPI Registry, monthly file: authorized official of each organization",
    publisher: "CMS",
    url: RAW.nppes.url,
    version: "November 2026 V2",
    dataYear: 2026,
    raw: ["nppes"],
    sort: "npi",
  }),
  d({
    table: "hcpcs_rvus",
    title: "Physician Fee Schedule Relative Value File (PPRRVU), 2024",
    publisher: "CMS",
    url: RAW.pfs_rvu.url,
    version: "RVU24D, October 2024 release (released 2024-08-09)",
    // The year of the medicare_service volumes it prices (see RAW.pfs_rvu).
    dataYear: 2024,
    raw: ["pfs_rvu"],
    sort: "hcpcs_code",
  }),
  d({
    table: "asc_procedures",
    title: "ASC Payment System Addendum AA: covered surgical procedures (with Addendum DD1 payment indicators)",
    publisher: "CMS",
    url: RAW.asc_addenda.url,
    version: "October 2026 (file of 2026-10-09)",
    dataYear: 2026,
    raw: ["asc_addenda"],
    sort: "hcpcs_code",
  }),
  d({
    table: "provider_wrvus",
    title: "Work RVUs per clinician: Medicare Part B volumes priced with Physician Fee Schedule work RVUs",
    publisher: "Openpipe Health (derived from CMS)",
    url: RAW.medicare_service.url,
    version: "volumes R26 P05 V10 (2024); work RVUs RVU24D (2024); ASC list October 2026",
    dataYear: 2024,
    raw: [],
    after: ["medicare_service", "medicare_provider", "hcpcs_rvus", "asc_procedures"],
    bulk: true,
    sort: "specialty, state",
  }),
  d({
    table: "rollup_wrvu_specialty",
    title: "Rollup: Medicare work RVU percentiles per clinician, by specialty and state",
    publisher: "Openpipe Health (derived from CMS)",
    url: RAW.medicare_service.url,
    version: "volumes R26 P05 V10 (2024); work RVUs RVU24D (2024)",
    dataYear: 2024,
    raw: [],
    after: ["provider_wrvus"],
    sort: "specialty, state",
  }),
  d({
    table: "rollup_site_of_service",
    title: "Rollup: facility versus office share of Medicare services by HCPCS code and state",
    publisher: "Openpipe Health (derived from CMS)",
    url: RAW.medicare_service.url,
    version: "volumes R26 P05 V10 (2024); ASC list October 2026; global periods RVU24D (2024)",
    dataYear: 2024,
    raw: [],
    after: ["medicare_service", "hcpcs_rvus", "asc_procedures"],
    sort: "hcpcs_code, state",
  }),
  d({
    table: "dme_referrers",
    title: "Medicare Durable Medical Equipment, Devices & Supplies, by Referring Provider",
    publisher: "CMS",
    url: RAW.dme_referrers.url,
    version: "RY26 P05 V10",
    dataYear: 2024,
    raw: ["dme_referrers"],
    sort: "state, specialty",
  }),
  d({
    table: "dme_referrer_services",
    title: "Medicare Durable Medical Equipment, Devices & Supplies, by Referring Provider and Service",
    publisher: "CMS",
    url: RAW.dme_referrer_services.url,
    version: "RY26 P05 V10",
    dataYear: 2024,
    raw: ["dme_referrer_services"],
    bulk: true,
    sort: "hcpcs_code, state",
  }),
  d({
    table: "dme_suppliers",
    title: "Medicare Durable Medical Equipment, Devices & Supplies, by Supplier",
    publisher: "CMS",
    url: RAW.dme_suppliers.url,
    version: "RY26 P05 V10",
    dataYear: 2024,
    raw: ["dme_suppliers"],
    sort: "state, specialty",
  }),
  d({
    table: "dme_supplier_services",
    title: "Medicare Durable Medical Equipment, Devices & Supplies, by Supplier and Service",
    publisher: "CMS",
    url: RAW.dme_supplier_services.url,
    version: "RY26 P05 V10",
    dataYear: 2024,
    raw: ["dme_supplier_services"],
    sort: "hcpcs_code, state",
  }),
  d({
    table: "provider_history",
    title: "Provider identities as reported in Medicare Part B, Part D and DME files",
    publisher: "CMS", url: RAW.partd_provider.url, version: "Medicare utilization 2024",
    dataYear: 2024, raw: ["partd_provider"], after: ["medicare_provider", "dme_referrers", "dme_suppliers"],
    gold: false, sort: "npi, year",
  }),
  d({
    table: "dme_hcpcs",
    title: "HCPCS Level II codes reported in Medicare equipment claims",
    publisher: "CMS", url: RAW.hcpcs_level_ii.url, version: "October 2024 ANWEB v2",
    dataYear: 2024, raw: ["hcpcs_level_ii"], after: ["dme_referrer_services", "dme_supplier_services"],
    gold: false, sort: "hcpcs_code, year",
  }),
  d({
    table: "optouts",
    title: "Opt Out Affidavits",
    publisher: "CMS",
    url: RAW.optouts.url,
    version: "October 2026 (last updated 2026-11-16)",
    dataYear: 2026,
    raw: ["optouts"],
    sort: "state, specialty",
  }),
  d({
    table: "clinical_labs",
    title: "Provider of Services File - Clinical Laboratories (active CLIA certificates)",
    publisher: "CMS",
    url: RAW.clia_labs.url,
    version: "Q3 2026",
    dataYear: 2026,
    raw: ["clia_labs"],
    sort: "state, lab_type",
  }),
  // ---------- risk, compliance and staffing events (each SQL file names the table's event date) ----------
  d({
    table: "nursing_home_penalties",
    title: "Nursing homes: Penalties (fines and payment denials)",
    publisher: "CMS",
    url: RAW.risk_nh_penalties.url,
    version: "Nov 2026 (processed 2026-11-01)",
    dataYear: 2026,
    raw: ["risk_nh_penalties"],
    sort: "facility_id, penalty_date",
  }),
  d({
    table: "nursing_home_deficiencies",
    title: "Nursing homes: Health Deficiencies",
    publisher: "CMS",
    url: RAW.risk_nh_health_citations.url,
    version: "Nov 2026 (processed 2026-11-01)",
    dataYear: 2026,
    raw: ["risk_nh_health_citations"],
    bulk: true,
    sort: "facility_id, survey_date, tag",
  }),
  d({
    table: "nursing_home_chains",
    title: "Nursing Home Chain Performance Measures",
    publisher: "CMS",
    url: RAW.risk_nh_chain_performance.url,
    version: "2026-10 release (file dated 2026-11-11)",
    dataYear: 2026,
    raw: ["risk_nh_chain_performance"],
  }),
  d({
    table: "nursing_home_staffing",
    title: "Payroll Based Journal Daily Nurse and Non-Nurse Staffing, rolled up per nursing home and quarter",
    publisher: "CMS; quarterly roll-up by Openpipe Health",
    url: RAW.risk_pbj_nurse_2026q2.url,
    version: "CY2025 Q3 to CY2026 Q2 (nurse + non-nurse)",
    dataYear: 2026,
    raw: [
      "risk_pbj_nurse_2025q3", "risk_pbj_nurse_2025q4", "risk_pbj_nurse_2026q1", "risk_pbj_nurse_2026q2",
      "risk_pbj_nonnurse_2025q3", "risk_pbj_nonnurse_2025q4", "risk_pbj_nonnurse_2026q1", "risk_pbj_nonnurse_2026q2",
    ],
    sort: "facility_id, quarter_start",
  }),
  d({
    table: "exclusions",
    title: "List of Excluded Individuals/Entities (LEIE)",
    publisher: "HHS Office of Inspector General",
    url: RAW.risk_leie.url,
    version: "November 2026 update, downloaded 2026-12-06",
    dataYear: 2026,
    raw: ["risk_leie"],
    sort: "state, exclusion_date",
  }),
  d({
    table: "medicare_revocations",
    title: "Revoked Medicare Providers and Suppliers",
    publisher: "CMS",
    url: RAW.risk_medicare_revocations.url,
    version: "2026-10-21 extract",
    dataYear: 2026,
    raw: ["risk_medicare_revocations"],
  }),
  d({
    table: "hipaa_breaches",
    title: "Breach Portal: breaches of unsecured protected health information affecting 500 or more individuals",
    publisher: "HHS Office for Civil Rights",
    url: RAW.risk_ocr_breaches.url,
    version: "portal export, downloaded 2026-12-06",
    dataYear: 2026,
    raw: ["risk_ocr_breaches"],
    sort: "submission_date DESC, id",
  }),
  d({
    table: "h1b_lca",
    title: "H-1B, H-1B1 and E-3 Labor Condition Applications: health care employers, clinical and health IT occupations",
    publisher: "US Department of Labor, Office of Foreign Labor Certification",
    url: RAW.risk_h1b_lca.url,
    version: "FY2026 Q1 to Q4 (decisions 2025-10-01 to 2026-09-30)",
    dataYear: 2026,
    raw: ["risk_h1b_lca"],
    sort: "worksite_state, employer_name, decision_date",
  }),
  // ---------- IRS Form 990: nonprofit hospitals ----------
  d({
    table: "hospital_990_filings",
    title: "IRS return identifiers, forms and Schedule H coverage for nonprofit hospital filers",
    publisher: "Internal Revenue Service (e-file returns)", url: RAW.irs990_hospitals.url,
    version: "TEOS e-file batches through 2026_TEOS_XML_10A", dataYear: 2024,
    raw: ["irs990_hospitals"], gold: false, sort: "ein, tax_year",
  }),
  d({
    table: "hospital_990",
    title: "IRS Form 990 and 990-EZ: nonprofit hospital finances and Schedule H community benefit",
    publisher: "Internal Revenue Service (e-file returns)",
    url: RAW.irs990_hospitals.url,
    version: "TEOS e-file batches through 2026_TEOS_XML_10A (990 and 990-EZ, tax years 2016 to 2025)",
    dataYear: 2024,
    raw: ["irs990_hospitals"],
    sort: "ein, tax_year",
  }),
  d({
    table: "hospital_990_facilities",
    title: "IRS Schedule H Part V: hospital facilities of each nonprofit filer, matched to Medicare CCN",
    publisher: "Internal Revenue Service (e-file returns)",
    url: RAW.irs990_hospitals.url,
    version: "latest Schedule H filing of each organisation",
    dataYear: 2024,
    raw: ["irs990_hospitals"],
    sort: "state, ein",
  }),
  d({
    table: "hospital_990_people",
    title: "IRS Forms 990 and 990-EZ: officers, directors, key and highest-paid employees of nonprofit hospitals",
    publisher: "Internal Revenue Service (e-file returns)",
    url: RAW.irs990_hospitals.url,
    version: "TEOS e-file batches through 2026_TEOS_XML_10A (tax years 2016 to 2025)",
    dataYear: 2024,
    raw: ["irs990_hospitals"],
    sort: "ein, tax_year",
  }),
  d({
    table: "hospital_990_bonds",
    title: "IRS Schedule K: tax-exempt bond issues of nonprofit hospitals",
    publisher: "Internal Revenue Service (e-file returns)",
    url: RAW.irs990_hospitals.url,
    version: "latest Schedule K filing of each Schedule H organisation",
    dataYear: 2024,
    raw: ["irs990_hospitals"],
    gold: false,
    sort: "ein, issue_date",
  }),
  // ---------- batch 4: ASC/IRF/LTCH quality, NH fire/inspections/summary, DME locations, DAC clinician directory & utilization ----------
  d({
    table: "asc_quality",
    title: "Ambulatory Surgical Center Quality Measures - Facility (Care Compare)",
    publisher: "CMS",
    url: RAW.fac_asc_facility.url,
    version: "2025 quality reporting (modified 2026-10-27)",
    dataYear: 2025,
    raw: ["fac_asc_facility"],
    sort: "state, facility_id, npi",
  }),
  d({
    table: "irf_measures",
    title: "Inpatient Rehabilitation Facility - Provider Data (Care Compare quality measures)",
    publisher: "CMS",
    url: RAW.fac_irf_provider_data.url,
    version: "Sep 2026 release (modified 2026-09-11)",
    dataYear: 2025,
    raw: ["fac_irf_provider_data"],
    sort: "measure_code, facility_id",
  }),
  d({
    table: "ltch_measures",
    title: "Long-Term Care Hospital - Provider Data (Care Compare quality measures)",
    publisher: "CMS",
    url: RAW.fac_ltch_provider_data.url,
    version: "Sep 2026 release (modified 2026-09-11)",
    dataYear: 2025,
    raw: ["fac_ltch_provider_data"],
    sort: "measure_code, facility_id",
  }),
  d({
    table: "nursing_home_fire_deficiencies",
    title: "Nursing homes: Fire Safety Deficiencies (Life Safety Code K-tags and Emergency Preparedness E-tags)",
    publisher: "CMS",
    url: RAW.risk_nh_fire_citations.url,
    version: "Nov 2026 (processed 2026-11-01)",
    dataYear: 2026,
    raw: ["risk_nh_fire_citations"],
    sort: "facility_id, survey_date, tag",
  }),
  d({
    table: "nursing_home_inspections",
    title: "Nursing homes: Inspection Dates (standard, complaint, fire safety and infection control surveys)",
    publisher: "CMS",
    url: RAW.risk_nh_survey_dates.url,
    version: "Nov 2026 (processed 2026-11-01)",
    dataYear: 2026,
    raw: ["risk_nh_survey_dates"],
    sort: "facility_id, survey_date, survey_type",
  }),
  d({
    table: "nursing_home_survey_summary",
    title: "Nursing homes: Survey Summary (health and fire safety deficiency counts by category per inspection cycle)",
    publisher: "CMS",
    url: RAW.risk_nh_survey_summary.url,
    version: "Nov 2026 (processed 2026-11-01)",
    dataYear: 2026,
    raw: ["risk_nh_survey_summary"],
    sort: "facility_id, inspection_cycle",
  }),
  d({
    table: "dme_supplier_locations",
    title: "Medical Equipment Suppliers directory (Care Compare), linked to DME supplier NPIs",
    publisher: "CMS; NPI link by Openpipe Health",
    url: RAW.dme_supplier_locations.url,
    version: "modified 2026-12-06",
    dataYear: 2026,
    raw: ["dme_supplier_locations"],
    after: ["dme_suppliers", "providers"],
    sort: "state, zip5, provider_id",
  }),
  d({
    table: "clinician_locations",
    title: "Doctors and Clinicians: National Downloadable File (clinician x practice location)",
    publisher: "CMS",
    url: RAW.dac_ndf.url,
    version: "release 2026-11-12 (modified 2026-10-30)",
    dataYear: 2026,
    raw: ["dac_ndf"],
    bulk: true,
    sort: "state, primary_specialty, npi",
  }),
  d({
    table: "clinician_utilization",
    title: "Doctors and Clinicians: Utilization Data (procedure category volume and percentile per clinician)",
    publisher: "CMS",
    url: RAW.dac_utilization.url,
    version: "modified 2026-10-02",
    dataYear: 2025,
    raw: ["dac_utilization"],
    sort: "procedure_category, npi",
  }),
  // ---------- signals: dated events ----------
  // Order matters: the five source tables read providers, medicare_provider, hospitals and facilities; signals reads all five.
  d({
    table: "pending_enrollments",
    title: "Pending Initial Logging and Tracking: Physicians + Non Physicians",
    publisher: "CMS",
    url: RAW.pending_physicians.url,
    version: "file of 2026-12-03, released 2026-12-04 (applications pending 2026-11-22 to 2026-11-28)",
    dataYear: 2026,
    released: "2026-12-04",
    raw: ["pending_physicians", "pending_non_physicians"],
    after: ["providers", "medicare_provider"],
  }),
  d({
    table: "ownership_changes",
    title: "Hospital Change of Ownership + Skilled Nursing Facility Change of Ownership, with their Owner Information files",
    publisher: "CMS",
    url: RAW.hospital_chow.url,
    version: "2026-09-29 extract (Q3 2026), released 2026-10-19",
    dataYear: 2026,
    released: "2026-10-19",
    raw: ["hospital_chow", "hospital_chow_owners", "snf_chow", "snf_chow_owners"],
    after: ["hospitals", "facilities"],
  }),
  d({
    table: "price_transparency_actions",
    title: "Hospital Price Transparency Enforcement Activities and Outcomes",
    publisher: "CMS; hospital CCN link by Openpipe Health",
    url: RAW.price_transparency.url,
    version: "July 2026, released 2026-08-14",
    dataYear: 2026,
    released: "2026-08-14",
    raw: ["price_transparency", "care_general"],
    after: ["hospitals"],
  }),
  d({
    table: "hospital_readmissions",
    title: "Hospital Readmissions Reduction Program (Care Compare) + FY 2026 IPPS Final Rule HRRP Supplemental Data File",
    publisher: "CMS",
    url: RAW.hrrp.url,
    version: "fiscal year 2026 (discharges 2021-07-01 to 2024-06-30); Care Compare file modified 2026-01-26, supplemental file of 2025-09-16",
    dataYear: 2026,
    released: "2026-01-26",
    raw: ["hrrp", "hrrp_supplemental"],
    sort: "ccn, measure",
  }),
  d({
    table: "qpp_experience",
    title: "Quality Payment Program Experience",
    publisher: "CMS",
    url: RAW.qpp_experience.url,
    version: "performance year 2024 (payment year 2026), released 2026-05-19",
    dataYear: 2024,
    released: "2026-05-19",
    raw: ["qpp_experience"],
    gold: false,
    sort: "practice_state, clinician_specialty",
  }),
  d({
    table: "signals",
    title: "Signals: dated events per clinician, organization, hospital and nursing home (pending enrollments, ownership changes, price transparency enforcement, readmission/MIPS/nursing-home penalties, OIG exclusions, Medicare revocations and opt-outs)",
    publisher: "Openpipe Health (derived from CMS and HHS OIG)",
    url: "https://data.cms.gov/",
    version: "pending enrollments 2026-12-04; ownership changes 2026-10-19; price transparency July 2026; readmissions FY 2026; QPP PY 2024; nursing home penalties 2026-11-01; OIG exclusions Nov 2026; Medicare revocations 2026-10-21; opt-outs 2026-11-16",
    dataYear: 2026,
    raw: [],
    after: [
      "pending_enrollments", "ownership_changes", "price_transparency_actions", "hospital_readmissions", "qpp_experience",
      "nursing_home_penalties", "exclusions", "medicare_revocations", "optouts",
      "providers", "hospitals", "facilities",
    ],
    sort: "signal_type, state, event_date DESC NULLS LAST, id",
  }),
  // ---------- batch 6: non-CMS federal sources (HRSA, CDC PLACES, Census ACS/crosswalk, FDA devices & drug shortages, NUCC) ----------
  d({
    table: "hrsa_hpsa",
    title: "Health Professional Shortage Areas (HPSA): Primary Care, Mental Health and Dental Health",
    publisher: "HRSA",
    url: RAW.hrsa_hpsa_pc.url,
    version: "HRSA Data Warehouse daily download, 2026-12-08",
    dataYear: 2026,
    raw: ["hrsa_hpsa_pc", "hrsa_hpsa_mh", "hrsa_hpsa_dh"],
    sort: "state, discipline, county_fips, hpsa_id",
  }),
  d({
    table: "hrsa_mua",
    title: "Medically Underserved Areas and Populations (MUA/P)",
    publisher: "HRSA",
    url: RAW.hrsa_mua.url,
    version: "HRSA Data Warehouse daily download, 2026-12-08",
    dataYear: 2026,
    raw: ["hrsa_mua"],
    sort: "state, county_fips, mua_id",
  }),
  d({
    table: "cdc_places_county",
    title: "PLACES: Local Data for Better Health, County Data (chronic disease, prevention and social needs)",
    publisher: "CDC",
    url: RAW.cdc_places_county.url,
    version: "2025 release (GIS Friendly Format)",
    dataYear: 2025,
    raw: ["cdc_places_county"],
    sort: "state, county_fips",
  }),
  d({
    table: "cdc_places_zcta",
    title: "PLACES: Local Data for Better Health, ZCTA5 Data (chronic disease, prevention and social needs by ZIP)",
    publisher: "CDC",
    url: RAW.cdc_places_zcta.url,
    version: "2025 release (GIS Friendly Format)",
    dataYear: 2025,
    raw: ["cdc_places_zcta"],
    sort: "zip5",
  }),
  d({
    table: "census_acs_county",
    title: "American Community Survey (ACS) 5-Year Estimates: demographics, age 65+, income, poverty and uninsured rate by county",
    publisher: "US Census Bureau",
    url: RAW.census_acs_2024.url,
    version: "2020-2024 5-Year Summary File",
    dataYear: 2024,
    raw: ["census_acs_2024"],
    sort: "state, county_fips",
  }),
  d({
    table: "census_acs_zcta",
    title: "American Community Survey (ACS) 5-Year Estimates: demographics, age 65+, income, poverty and uninsured rate by ZCTA5",
    publisher: "US Census Bureau",
    url: RAW.census_acs_2024.url,
    version: "2020-2024 5-Year Summary File",
    dataYear: 2024,
    raw: ["census_acs_2024"],
    sort: "zip5",
  }),
  d({
    table: "zip_county_crosswalk",
    title: "2020 ZCTA5-to-County Relationship File (ZIP-to-county FIPS bridge with land-area shares)",
    publisher: "US Census Bureau",
    url: RAW.census_zcta_county.url,
    version: "2020 Census relationship file",
    dataYear: 2020,
    raw: ["census_zcta_county", "census_zcta_cousub", "census_ct_regions"],
    sort: "zip5, county_fips",
  }),
  d({
    table: "fda_device_510k",
    title: "FDA 510(k) Premarket Notification Clearances (medical devices)",
    publisher: "FDA (openFDA)",
    url: "https://download.open.fda.gov/device/510k/device-510k-0001-of-0001.json.zip",
    version: "openFDA export 2026-12-07",
    dataYear: 2026,
    raw: ["openfda_batch6"],
    sort: "decision_date DESC NULLS LAST, k_number",
  }),
  d({
    table: "fda_device_recalls",
    title: "FDA Medical Device Recalls and Enforcement Classifications (Class I/II/III)",
    publisher: "FDA (openFDA)",
    url: "https://download.open.fda.gov/device/recall/device-recall-0001-of-0001.json.zip",
    version: "openFDA export 2026-12-07 (device/recall joined with device/enforcement)",
    dataYear: 2026,
    raw: ["openfda_batch6"],
    sort: "event_date_initiated DESC NULLS LAST, cfres_id",
  }),
  d({
    table: "fda_device_registrations",
    title: "FDA Medical Device Establishment Registrations and Device Listings",
    publisher: "FDA (openFDA)",
    url: "https://download.open.fda.gov/device/registrationlisting/device-registrationlisting-0001-of-0002.json.zip",
    version: "openFDA export 2026-12-16",
    dataYear: 2026,
    raw: ["openfda_registrations"],
    gold: false,
    sort: "country_code, state, product_code, registration_number",
  }),
  d({
    table: "fda_drug_shortages",
    title: "FDA Drug Shortages (active, resolved and discontinued drugs)",
    publisher: "FDA (openFDA)",
    url: "https://download.open.fda.gov/drug/shortages/drug-shortages-0001-of-0001.json.zip",
    version: "openFDA export 2026-12-07",
    dataYear: 2026,
    raw: ["openfda_batch6"],
    sort: "status, update_date DESC NULLS LAST, generic_name",
  }),
  d({
    table: "procedure_volumes", title: "Annual Medicare Part B procedure volume by provider",
    publisher: "CMS", url: "https://data.cms.gov/provider-summary-by-type-of-service/medicare-physician-other-practitioners/medicare-physician-other-practitioners-by-provider-and-service", version: "2022–2024, by provider and service", dataYear: 2024,
    raw: ["service_2022", "service_2023"], after: ["medicare_service"], gold: false, sort: "npi, hcpcs_code, year",
  }),
  d({
    table: "group_changes", title: "Monthly additions and removals in Medicare group reassignments",
    publisher: "CMS", url: "https://data.cms.gov/provider-characteristics/medicare-provider-supplier-enrollment/revalidation-reassignment-list", version: "October–December 2026", dataYear: 2026,
    raw: ["reassignment_10", "reassignment_11", "reassignment"], gold: false, sort: "npi, as_of",
  }),
  d({
    table: "provider_changes", title: "Primary practice address and authorized official changes",
    publisher: "CMS", url: RAW.nppes_dec.url, version: "NPPES V2 November–December 2026", dataYear: 2026,
    raw: ["nppes_dec"], after: ["providers", "org_officials"], gold: false, sort: "npi",
  }),
  d({
    table: "practice_ehr", title: "Organizations and certified FHIR API developers with practice matches",
    publisher: "ASTP/ONC Lantern", url: RAW.lantern.url, version: "CHPL organization directory, daily", dataYear: 2026,
    raw: ["lantern"], after: ["groups", "clinician_locations"], gold: false, sort: "developer, organization_name",
  }),
  d({
    table: "practice_labs", title: "Physician office CLIA certificates matched to practice sites",
    publisher: "CMS", url: "https://data.cms.gov/provider-characteristics/hospitals-and-other-facilities/provider-of-services-file-clinical-laboratories", version: "Care Compare and CLIA 2026", dataYear: 2026,
    raw: [], after: ["clinical_labs", "clinician_locations", "groups"], gold: false, sort: "group_pac_id",
  }),
  d({
    table: "medicaid_spending", title: "Annual Medicaid spending by billing NPI and procedure",
    publisher: "HHS", url: "https://opendata.hhs.gov/datasets/medicaid-provider-spending/", version: "2018–2024, February 9 2026 release", dataYear: 2024,
    raw: ["medicaid_provider"], gold: false, sort: "npi, hcpcs_code, year",
  }),
  d({
    table: "marketplace_plans", title: "Individual Marketplace plans and networks",
    publisher: "CMS", url: "https://www.cms.gov/marketplace/resources/data/public-use-files", version: "2026 Exchange public use files", dataYear: 2026,
    raw: ["qhp_plan", "qhp_network"], gold: false, sort: "state, issuer_id",
  }),
  d({
    table: "marketplace_providers", title: "Provider listings in five Marketplace directories in Oregon and Wisconsin",
    publisher: "Kaiser Permanente, Providence, HealthPartners, MercyCare, Network Health", url: "https://download.cms.gov/marketplace-puf/2026/machine-readable-url-puf.zip", version: "Plan year 2026", dataYear: 2026,
    raw: ["qhp_kaiser1", "qhp_hp1", "qhp_mercy1", "qhp_net1", "qhp_orpay1", "qhp_orpay2", "qhp_orpay3"], after: ["marketplace_plans"], gold: false, sort: "npi, plan_id",
  }),
  d({
    table: "hospital_rates", title: "Negotiated dollar rates reported by seven New York hospitals",
    publisher: "Rochester Regional Health", url: "https://www.rochesterregional.org/cms-hpt.txt", version: "2026-04-01, template 3.0.0", dataYear: 2026,
    raw: ["hpt_330030", "hpt_330073", "hpt_330125", "hpt_330265", "hpt_330197", "hpt_331315", "hpt_331322"], gold: false, sort: "ccn, code_type, billing_code",
  }),
  d({
    table: "employer_health_plans", title: "Form 5500 employer health plans and reported benefit arrangements",
    publisher: "US Department of Labor", url: RAW.dol_5500.url, version: "2024 latest filings, code 4A", dataYear: 2024,
    raw: ["dol_5500"], gold: false, sort: "sponsor_ein",
  }),
  d({
    table: "benefit_advisers", title: "Form 5500 insurance brokers and contract administrators",
    publisher: "US Department of Labor", url: RAW.dol_sch_a.url, version: "2024 Schedules A and C", dataYear: 2024,
    raw: ["dol_sch_a", "dol_sch_a_part1", "dol_sch_c_part1_item2", "dol_sch_c_part1_item2_codes"], after: ["employer_health_plans"], gold: false, sort: "filing_id",
  }),
  d({
    table: "covered_entities", title: "Participating 340B covered entities and sites",
    publisher: "HRSA", url: RAW.hrsa_340b.url, version: "340B OPAIS daily public export", dataYear: 2026,
    raw: ["hrsa_340b"], gold: false, sort: "entity_id",
  }),
  d({
    table: "covered_entity_npis", title: "Reported NPI links for participating 340B sites",
    publisher: "HRSA", url: RAW.hrsa_340b.url, version: "340B OPAIS daily public export", dataYear: 2026,
    raw: ["hrsa_340b"], gold: false, sort: "npi",
  }),
  d({
    table: "transaction_notices", title: "California, Massachusetts and Oregon health care transaction notices",
    publisher: "CA OHCA, MA HPC and Oregon Health Authority", url: RAW.oregon_hcmo.url, version: "Public state transaction review lists", dataYear: 2026,
    raw: ["oregon_hcmo", "california_mcn", "massachusetts_mcn"], gold: false,
  }),
  d({
    table: "pubmed_coauthors", title: "PubMed coauthor pairs with candidate clinician matches",
    publisher: "National Library of Medicine", url: RAW.pubmed.url, version: "2025, six journals, articles with abstracts", dataYear: 2025,
    raw: ["pubmed"], after: ["providers"], gold: false, sort: "npi",
  }),
  d({
    table: "certificate_applications", title: "North Carolina certificate of need applications",
    publisher: "NC DHHS", url: RAW.nc_con.url, version: "2026 application logs through December reviews", dataYear: 2026,
    raw: ["nc_con"], gold: false, sort: "project_id",
  }),
  d({
    table: "medicaid_enrollment", title: "Active Medicaid and CHIP provider enrollment periods",
    publisher: "HHS", url: "https://opendata.hhs.gov/datasets/medicaid-provider-enrollment-segments/", version: "2018–2024, July 24 2026 release", dataYear: 2024,
    raw: ["medicaid_enrollment"], gold: false, sort: "npi, state, program, observed_from",
  }),
  d({
    table: "medicaid_drug_claims", title: "Medicaid drug spending by billing and prescribing NPI",
    publisher: "HHS", url: "https://opendata.hhs.gov/datasets/medicaid-provider-spending-ndc/", version: "2018–2024, July 24 2026 release", dataYear: 2024,
    raw: ["medicaid_ndc"], gold: false, sort: "prescriber_npi, ndc, year",
  }),
  d({
    table: "nucc_taxonomy",
    title: "NUCC Health Care Provider Taxonomy Code Set",
    publisher: "NUCC",
    url: RAW.nucc.url,
    version: "NUCC taxonomy 26.1",
    dataYear: 2026,
    raw: ["nucc"],
    sort: "taxonomy_code",
  }),
];

for (const [key, pin] of Object.entries(REFRESH_PINS)) RAW[key].url = pin.url;
export const BUILD_DATASETS = DATASETS.map(dataset => ({ ...dataset }));

// Carry release provenance through tables built from other Parquet files.
const sourceKeys = new Map<string, Set<string>>();
for (const [i, dataset] of BUILD_DATASETS.entries()) {
  const keys = new Set(dataset.raw);
  for (const parent of dataset.after ?? []) {
    for (const key of sourceKeys.get(parent) ?? []) keys.add(key);
  }
  sourceKeys.set(dataset.table, keys);
  const updates = [...keys].sort().filter((key) => REFRESH_PINS[key]);
  if (!updates.length) continue;
  const primaryKey = updates.find((key) => ORIGINAL_RAW_URLS[key] === dataset.url);
  const primary = primaryKey ? REFRESH_PINS[primaryKey] : undefined;
  if (primary) dataset.url = primary.url;
  const periodYear = (period?: string) => Number(period?.match(/^\d{4}/)?.[0]);
  if (primary && dataset.dataYear === periodYear(primary.originalPeriod) && periodYear(primary.period)) {
    dataset.dataYear = periodYear(primary.period);
  }
  if (dataset.released && primary?.released) dataset.released = primary.released.slice(0, 10);
  if (!updates.some(key => REFRESH_PINS[key].released || REFRESH_PINS[key].period)) continue;
  dataset.version += ` | CMS refresh: ${updates.map((key) => {
    const pin = REFRESH_PINS[key];
    return `${key} ${[pin.period, pin.released, pin.url].filter(Boolean).join(" ")}`;
  }).join("; ")}`;
  DATASETS[i] = { ...dataset };
}
