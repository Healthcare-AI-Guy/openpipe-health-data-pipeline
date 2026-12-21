SELECT upper(project_id) AS project_id, county, facility_id, facility, nullif(project_type, '') AS project_type, proposal,
  strptime(received, '%m/%d/%Y')::DATE AS received, capital::BIGINT AS capital,
  strptime(comments_due, '%m/%d/%Y')::DATE AS comments_due, source_url
FROM read_json('{{raw}}/nc_con.json', columns={
  project_id:'VARCHAR', county:'VARCHAR', facility_id:'VARCHAR', facility:'VARCHAR',
  project_type:'VARCHAR', proposal:'VARCHAR', received:'VARCHAR', capital:'BIGINT',
  comments_due:'VARCHAR', source_url:'VARCHAR'})
