-- ClinicalTrials.gov: every interventional study with at least one US site. Flattened from the API download by
-- pipeline/fetch/ctgov.ts (one row per study).
SELECT
  nct_id,
  title,
  status,
  phase,
  CAST(start_date AS DATE) AS start_date,
  CAST(primary_completion_date AS DATE) AS primary_completion_date,
  CAST(last_update_date AS DATE) AS last_update_date,
  CAST(enrollment AS INTEGER) AS enrollment,
  conditions,
  intervention_types,
  interventions,
  sponsor,
  sponsor_class,
  CAST(us_sites AS INTEGER) AS us_sites,
  CAST(us_states AS INTEGER) AS us_states
FROM read_json('{{raw}}/ctgov/trials.ndjson', format = 'newline_delimited', columns = {
  nct_id: 'VARCHAR', title: 'VARCHAR', status: 'VARCHAR', phase: 'VARCHAR', start_date: 'VARCHAR', primary_completion_date: 'VARCHAR',
  last_update_date: 'VARCHAR', enrollment: 'BIGINT', conditions: 'VARCHAR', intervention_types: 'VARCHAR', interventions: 'VARCHAR',
  sponsor: 'VARCHAR', sponsor_class: 'VARCHAR', us_sites: 'INTEGER', us_states: 'INTEGER'
})
