SELECT 'NC' AS state, upper(project_id) AS project_id, county, facility_id, facility, nullif(project_type, '') AS project_type, proposal,
  strptime(received, '%m/%d/%Y')::DATE AS received, capital::BIGINT AS capital,
  strptime(comments_due, '%m/%d/%Y')::DATE AS comments_due, NULL::VARCHAR AS status, NULL::DATE AS status_date, source_url
FROM read_json('{{raw}}/nc_con.json', columns={
  project_id:'VARCHAR', county:'VARCHAR', facility_id:'VARCHAR', facility:'VARCHAR',
  project_type:'VARCHAR', proposal:'VARCHAR', received:'VARCHAR', capital:'BIGINT',
  comments_due:'VARCHAR', source_url:'VARCHAR'})
UNION ALL
-- New York publishes every application since 1974 with its latest status. Entries without a received date are empty stubs.
SELECT 'NY', con_project_number, coalesce(nullif(project_site_county_name, ''), nullif(main_site_county_name, '')), nullif(facility_id, ''),
  nullif(trim(facility_name), ''), nullif(trim(regexp_replace(submission_type_s, '^Application - ', '')), ''), nullif(trim(project_description), ''),
  left(application_received_date, 10)::DATE, round(TRY_CAST(project_cost AS DOUBLE))::BIGINT, NULL,
  nullif(project_status, ''), left(project_status_date, 10)::DATE, 'https://health.data.ny.gov/d/h343-jwie'
FROM read_csv('{{raw}}/ny_con.csv', header = true, all_varchar = true)
WHERE nullif(application_received_date, '') IS NOT NULL AND project_status IS DISTINCT FROM 'Established in Error'
