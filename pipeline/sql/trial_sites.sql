-- ClinicalTrials.gov: the US sites of each interventional study (facility name and place as the sponsor typed them).
-- A study that lists the same facility twice has two rows; id keeps them apart.
SELECT
  row_number() OVER (ORDER BY nct_id, state, city, facility) AS id,
  nct_id, facility, city, state, zip5, status AS recruitment_status
FROM read_json('{{raw}}/ctgov/sites.ndjson', format = 'newline_delimited', columns = {
  nct_id: 'VARCHAR', facility: 'VARCHAR', city: 'VARCHAR', state: 'VARCHAR', zip5: 'VARCHAR', status: 'VARCHAR'
})
