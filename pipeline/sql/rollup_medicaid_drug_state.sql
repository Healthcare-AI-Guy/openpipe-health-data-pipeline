-- Dashboard rollup: Medicaid drug volume per drug × state × year, from the medicaid_drug_state Parquet.
-- Sums skip suppressed cells (fewer than 11 prescriptions each); suppressed_cells counts them, so a reader can see
-- how much is hidden. When every cell of a drug in a state is suppressed the sums are NULL, not zero.
SELECT
  year, brand_name, generic_name, state,
  bool_or(name_source = 'partd') AS in_partd,
  CAST(sum(prescriptions) AS BIGINT) AS prescriptions,
  sum(units) AS units,
  sum(total_reimbursed) AS total_reimbursed,
  sum(medicaid_reimbursed) AS medicaid_reimbursed,
  CAST(sum(prescriptions) FILTER (utilization_type = 'FFS') AS BIGINT) AS ffs_prescriptions,
  CAST(sum(prescriptions) FILTER (utilization_type = 'MCO') AS BIGINT) AS mco_prescriptions,
  sum(total_reimbursed) FILTER (utilization_type = 'FFS') AS ffs_reimbursed,
  sum(total_reimbursed) FILTER (utilization_type = 'MCO') AS mco_reimbursed,
  CAST(count(DISTINCT ndc) AS INTEGER) AS ndcs,
  CAST(count(*) FILTER (suppressed) AS INTEGER) AS suppressed_cells
FROM read_parquet('{{parquet}}/medicaid_drug_state.parquet')
GROUP BY year, brand_name, generic_name, state
