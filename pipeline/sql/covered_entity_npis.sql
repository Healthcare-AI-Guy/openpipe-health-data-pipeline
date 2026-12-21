WITH ids AS (
  SELECT entity_id, try_cast(unnest(npis) AS BIGINT) AS npi
  FROM read_json('{{raw}}/hrsa_340b.ndjson',format='newline_delimited',columns={entity_id:'VARCHAR',npis:'VARCHAR[]'})
)
SELECT DISTINCT entity_id,npi FROM ids WHERE valid_npi(npi)
