-- Ambulatory surgery center detail from the POS iQIES file: operating and procedure rooms and the
-- surgical specialties each center told its certification survey it performs.
-- One row per surgery center in facilities that POS covers. "Not Available" becomes NULL.
SELECT
  p.prvdr_num AS facility_id,
  -- One center reports 5,112 operating rooms; counts above 100 are typing errors and become NULL.
  CASE WHEN TRY_CAST(p.oprtg_room_cnt AS INTEGER) <= 100 THEN TRY_CAST(p.oprtg_room_cnt AS INTEGER) END AS operating_rooms,
  CASE WHEN TRY_CAST(p.procedure_room_cnt AS INTEGER) <= 100 THEN TRY_CAST(p.procedure_room_cnt AS INTEGER) END AS procedure_rooms,
  CAST(try_strptime(p.asc_bgn_srvc_dt, '%m/%d/%Y') AS DATE) AS began_service_date,
  CASE p.orthpdc_srgry_sw WHEN 'Yes' THEN true WHEN 'No' THEN false END AS does_orthopedic,
  CASE p.opthmlgy_srgry_sw WHEN 'Yes' THEN true WHEN 'No' THEN false END AS does_ophthalmology,
  CASE p.endscpy_srgry_sw WHEN 'Yes' THEN true WHEN 'No' THEN false END AS does_endoscopy,
  CASE p.pain_srgry_sw WHEN 'Yes' THEN true WHEN 'No' THEN false END AS does_pain,
  CASE p.otlrynglgy_srgry_sw WHEN 'Yes' THEN true WHEN 'No' THEN false END AS does_ent,
  CASE p.plstc_srgry_sw WHEN 'Yes' THEN true WHEN 'No' THEN false END AS does_plastic,
  CASE p.ft_srgry_sw WHEN 'Yes' THEN true WHEN 'No' THEN false END AS does_foot,
  CASE p.ob_gyn_srgry_sw WHEN 'Yes' THEN true WHEN 'No' THEN false END AS does_ob_gyn,
  CASE p.dntl_srgry_sw WHEN 'Yes' THEN true WHEN 'No' THEN false END AS does_dental,
  CASE p.othr_srgry_sw WHEN 'Yes' THEN true WHEN 'No' THEN false END AS does_other
FROM read_csv('{{raw}}/fac/pos_iqies.csv', header = true, all_varchar = true) p
WHERE p.prvdr_type_id = '11' AND trim(p.pgm_trmntn_cd) = '00'
  AND p.prvdr_num IN (
    SELECT facility_id FROM read_parquet('{{parquet}}/facilities.parquet') WHERE facility_type = 'ambulatory_surgery_center'
  )
