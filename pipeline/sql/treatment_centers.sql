-- FindTreatment.gov (SAMHSA): mental health and substance use treatment facilities, as they describe themselves in
-- SAMHSA's yearly survey. A facility offering both kinds of care can have one row per kind (facility_type).
-- There is no NPI in the source and none is guessed here.
SELECT DISTINCT
  md5(concat_ws('|', typeFacility, name1, coalesce(name2, ''), coalesce(street1, ''), coalesce(street2, ''), city, state, zip, coalesce(phone, ''))) AS listing_id,
  CASE typeFacility WHEN 'SA' THEN 'substance_use' WHEN 'MH' THEN 'mental_health' WHEN 'OTP' THEN 'opioid_treatment_program' ELSE lower(typeFacility) END AS facility_type,
  trim(name1) AS name,
  nullif(trim(name2), '') AS program_name,
  nullif(trim(street1), '') AS address1,
  nullif(trim(street2), '') AS address2,
  trim(city) AS city,
  upper(trim(state)) AS state,
  CASE WHEN regexp_matches(zip, '^[0-9]{5}') THEN left(zip, 5) END AS zip5,
  nullif(left(regexp_replace(phone, '\D', '', 'g'), 10), '') AS phone,
  nullif(trim(website), '') AS website,
  services.TC AS care_types,
  services.SET AS settings,
  services.FOP AS ownership,
  services.PAY AS payment_accepted,
  services.AGE AS age_groups,
  services.OT AS opioid_treatment,
  services.LCA AS accreditation,
  try_cast(latitude AS DOUBLE) AS latitude,
  try_cast(longitude AS DOUBLE) AS longitude
FROM read_json('{{raw}}/samhsa_treatment.ndjson', format = 'newline_delimited', columns = {
  typeFacility: 'VARCHAR', name1: 'VARCHAR', name2: 'VARCHAR', street1: 'VARCHAR', street2: 'VARCHAR', city: 'VARCHAR', state: 'VARCHAR',
  zip: 'VARCHAR', phone: 'VARCHAR', website: 'VARCHAR', latitude: 'VARCHAR', longitude: 'VARCHAR',
  services: 'STRUCT(TC VARCHAR, "SET" VARCHAR, FOP VARCHAR, PAY VARCHAR, AGE VARCHAR, OT VARCHAR, LCA VARCHAR)'
})
WHERE typeFacility IS NOT NULL AND nullif(trim(name1), '') IS NOT NULL
QUALIFY row_number() OVER (PARTITION BY listing_id ORDER BY services::VARCHAR DESC) = 1
