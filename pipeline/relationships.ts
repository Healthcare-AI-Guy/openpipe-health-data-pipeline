const zips = "medicare_provider providers hospitals hospital_service_area facilities acos trial_sites trial_investigators nih_grants dme_referrers dme_suppliers optouts clinical_labs exclusions hospital_990_facilities dme_supplier_locations clinician_locations hrsa_hpsa zip_county_crosswalk fda_device_510k fda_device_recalls fda_device_registrations nppes_locations treatment_centers";
const counties = "hospital_ipps facilities ma_enrollment_county medicare_enrollment_county clinical_labs hrsa_hpsa hrsa_mua zip_county_crosswalk";
const nursing = "nursing_home_penalties nursing_home_deficiencies nursing_home_staffing nursing_home_fire_deficiencies nursing_home_inspections nursing_home_survey_summary";
const services = "medicare_service rollup_hcpcs_state rollup_site_of_service";

export const relationships = [
  ["providers", "npi", "medicare_provider medicare_service partd_provider partd_drug hospitals group_members open_payments open_payments_research open_payments_ownership clinician_facilities facilities trial_investigators nih_grants org_officials provider_wrvus dme_referrers dme_referrer_services dme_suppliers dme_supplier_services optouts exclusions medicare_revocations asc_quality dme_supplier_locations clinician_locations clinician_utilization pending_enrollments qpp_experience"],
  ["providers", "npi", "ownership_changes", "buyer_npi"],
  ["providers", "npi", "open_payments_research", "pi_npi"],
  ["providers", "npi", "ownership_changes", "seller_npi"],
  ["hospitals", "ccn", "hospital_owners hospital_quality hospital_measures hospital_ehr hospital_ehr_products hospital_systems hospital_drgs hospital_financials hospital_ipps hospital_adjustments hospital_service_area hospital_apcs hospital_990_facilities ownership_changes price_transparency_actions hospital_readmissions open_payments_research"],
  ["hospitals", "ccn", "facilities", "hospital_ccn"],
  ["hospitals", "ccn", "clinician_facilities", "ccn", "clinician_facilities.facility_type = 'Hospital'"],
  ["facilities", "facility_id", "clinician_facilities", "ccn", "clinician_facilities.facility_type <> 'Hospital'"],
  ["groups", "group_pac_id", "group_members aco_participants clinician_locations"],
  ["hcpcs", "code", services, "hcpcs_code"],
  ["hcpcs_rvus", "hcpcs_code", services],
  ["asc_procedures", "hcpcs_code", services],
  ["facilities", "facility_id", "snf_financials hha_financials facility_owners nursing_homes home_health_agencies hospices dialysis_facilities surgery_centers health_center_sites asc_quality irf_measures ltch_measures ownership_changes " + nursing],
  ["nursing_homes", "facility_id", nursing + " snf_financials"],
  ["home_health_agencies", "facility_id", "hha_financials"],
  ["surgery_centers", "facility_id", "asc_quality"],
  ["nursing_home_chains", "chain_id", "nursing_homes"],
  ["acos", "aco_id", "aco_participants"],
  ["trials", "nct_id", "trial_sites trial_investigators open_payments_research"],
  ["ma_plans", "contract_id, plan_id", "ma_enrollment_county"],
  ["hospital_990", "ein, tax_year", "hospital_990_facilities hospital_990_people hospital_990_bonds"],
  ["medicare_provider", "npi, year", "medicare_service provider_wrvus"],
  ["partd_provider", "npi, year", "partd_drug"],
  ["dme_referrers", "npi, year", "dme_referrer_services"],
  ["dme_suppliers", "npi, year", "dme_supplier_services"],
  ["census_acs_county", "county_fips", counties + " cdc_places_county"],
  ["cdc_places_county", "county_fips", counties],
  ["census_acs_zcta", "zip5", zips + " cdc_places_zcta"],
  ["cdc_places_zcta", "zip5", zips],
  ["nucc_taxonomy", "taxonomy_code", "providers provider_specialties"],
  ["fda_device_510k", "k_number", "fda_device_recalls fda_device_registrations"],
  ["fda_device_510k", "k_number", "fda_ai_devices", "submission_number"],
  ["npi_registry", "npi", "providers nppes_locations organization_aliases provider_endpoints provider_endpoint_domains provider_history"],
  ["providers", "npi", "provider_specialties medicare_ordering medicare_revalidations specialty_model_participants nppes_locations organization_aliases provider_endpoints provider_endpoint_domains provider_history"],
  ["provider_history", "npi, year", "medicare_provider medicare_service partd_provider partd_drug dme_referrers dme_referrer_services dme_suppliers dme_supplier_services"],
  ["dme_hcpcs", "hcpcs_code, year", "dme_referrer_services dme_supplier_services"],
  ["hospital_990_filings", "ein, tax_year", "hospital_990 hospital_990_people"],
  ["providers", "npi", "signals", "entity_id", "signals.entity_type IN ('clinician', 'organization')"],
  ["hospitals", "ccn", "signals", "entity_id", "signals.entity_type = 'hospital'"],
  ["nursing_homes", "facility_id", "signals", "entity_id", "signals.entity_type = 'nursing_home'"],
  ["providers", "npi", "procedure_volumes medicaid_spending group_changes provider_changes practice_ehr marketplace_network_members marketplace_providers covered_entity_npis pubmed_coauthors medicaid_enrollment health_funding"],
  ["health_funding", "offering_id", "health_funding_people"],
  ["providers", "npi", "medicaid_drug_claims", "billing_npi"],
  ["providers", "npi", "medicaid_drug_claims", "prescriber_npi"],
  ["providers", "npi", "pubmed_coauthors", "coauthor_npi"],
  ["hcpcs", "code", "procedure_volumes medicaid_spending", "hcpcs_code"],
  ["groups", "group_pac_id", "group_changes practice_ehr practice_labs"],
  ["clinical_labs", "clia_number", "practice_labs"],
  ["hospitals", "ccn", "hospital_rates covered_entities"],
  ["marketplace_networks", "year, state, issuer_id, network_id", "marketplace_plans marketplace_network_members"],
  ["marketplace_plans", "year, plan_id", "marketplace_providers"],
  ["employer_health_plans", "filing_id", "benefit_advisers"],
  ["covered_entities", "entity_id", "covered_entity_npis"],
  ["providers", "npi", "facility_enrollments facility_npi_links"],
  ["providers", "npi", "npd_providers", "npi", "npd_providers.registry_type = npd_providers.entity_type"],
  ["facility_enrollments", "enrollment_id", "facility_addresses"],
  ["facility_enrollments", "enrollment_id", "facility_npi_links", "enrollment_id", "facility_npi_links.enrollment_id IS NOT NULL"],
  ["hospitals", "ccn", "facility_npi_links", "facility_id", "facility_npi_links.facility_type = 'hospital' AND facility_npi_links.in_directory"],
  ["facilities", "facility_id", "facility_npi_links", "facility_id", "facility_npi_links.facility_type <> 'hospital' AND facility_npi_links.in_directory"],
  ["npd_providers", "npi, entity_type", "npd_network_members npd_affiliations npd_practices npd_fhir_links"],
  ["npd_organizations", "organization_id", "npd_providers npd_locations npd_fhir_endpoints npd_services npd_affiliations npd_practices"],
  ["npd_organizations", "organization_id", "npd_network_members npd_service_networks npd_plan_networks", "network_id"],
  ["npd_organizations", "organization_id", "npd_plans", "payer_id"],
  ["npd_services", "service_id", "npd_service_networks npd_service_locations"],
  ["npd_locations", "location_id", "npd_service_locations npd_practices"],
  ["npd_plans", "npd_plan_id", "npd_plan_networks"],
  ["npd_fhir_endpoints", "endpoint_id", "npd_fhir_links"],
].flatMap(([parent, key, children, foreign = key, scope]) => children.split(" ").map(child => {
  const fields = foreign.split(", ");
  const columns = key.split(", ");
  const terms = columns.map((col, i) => {
    const ref = `${parent}.${col}`;
    return [`${child}.${fields[i]}`, child === "signals" && col === "npi" ? `CAST(${ref} AS VARCHAR)` : ref];
  });
  const condition = (reverse = false) => terms.map(([a, b]) => reverse ? `${b} = ${a}` : `${a} = ${b}`).concat(scope || []).join(" AND ");
  return { parent, child, columns, fields, on: condition(), reverse: condition(true), scope, key: parent === "hcpcs" || foreign.endsWith("_npi") ? foreign : key };
}));
