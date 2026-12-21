SELECT id AS npd_plan_id, name, status, type[1].text AS plan_type,
  split_part(ownedBy.reference,'/',2) AS payer_id,
  split_part(identifier[2].value,'-',1) AS contract_id, split_part(identifier[2].value,'-',2) AS plan_id,
  left(period.start,10)::DATE AS effective_from, left(period.end,10)::DATE AS effective_through
FROM read_json('{{raw}}/npd/05-InsurancePlan.ndjson.zst', format='newline_delimited', columns={'id': 'VARCHAR', 'status': 'VARCHAR', 'period': 'STRUCT("start" VARCHAR,"end" VARCHAR)', 'type': 'STRUCT(text VARCHAR)[]', 'name': 'VARCHAR', 'identifier': 'STRUCT(system VARCHAR,value VARCHAR)[]', 'network': 'STRUCT(reference VARCHAR)[]', 'ownedBy': 'STRUCT(reference VARCHAR)', 'alias': 'VARCHAR[]'})
WHERE ends_with(identifier[2].system,'/cms_contract_id/plan/plan_id')
