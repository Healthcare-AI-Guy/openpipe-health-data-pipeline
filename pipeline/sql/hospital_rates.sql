WITH rates AS (
  SELECT parse_filename(filename,true) AS ccn, DATE '2026-04-01' AS updated,
    trim("code|1") AS billing_code, trim("code|1|type") AS code_type, billing_class, setting,
    nullif(trim(modifiers),'') AS modifiers, trim(payer_name) AS payer, trim(plan_name) AS plan,
    "standard_charge|negotiated_dollar"::DOUBLE AS negotiated_dollars,
    "standard_charge|methodology" AS methodology
  FROM read_csv('{{raw}}/hpt/*.csv',skip=2,header=true,all_varchar=true,filename=true,delim=',',quote='"',escape='"')
  WHERE "standard_charge|negotiated_dollar" IS NOT NULL AND "code|1" IS NOT NULL
    AND trim(payer_name)<>'' AND trim(plan_name)<>''
)
SELECT DISTINCT md5(to_json(r)) AS rate_id, r.*
FROM rates r WHERE negotiated_dollars > 0 AND isfinite(negotiated_dollars)
