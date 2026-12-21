SELECT entity_id, entity_type, trim(name) AS name, nullif(trim(site),'') AS site,
  start_date::DATE AS start_date, CASE WHEN regexp_full_match(ccn,'[0-9A-Z]{6}') THEN ccn END AS ccn,
  nullif(trim(city),'') AS city, nullif(trim(state),'') AS state,
  CASE WHEN regexp_full_match(left(zip,5),'[0-9]{5}') THEN left(zip,5) END AS zip5
FROM read_json('{{raw}}/hrsa_340b.ndjson',format='newline_delimited',
  columns={entity_id:'VARCHAR',entity_type:'VARCHAR',name:'VARCHAR',site:'VARCHAR',start_date:'VARCHAR',ccn:'VARCHAR',city:'VARCHAR',state:'VARCHAR',zip:'VARCHAR'})
