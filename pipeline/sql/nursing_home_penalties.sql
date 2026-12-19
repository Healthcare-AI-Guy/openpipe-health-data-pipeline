-- Nursing home penalties from Care Compare "Penalties": one row per fine or payment denial CMS
-- imposed in the last three years. Event date: penalty_date.
-- A fine has an amount; a payment denial has a start date and a length. The source has no row id,
-- so id is a row number in a fixed order (it changes when the file is reloaded).
-- facility_id is the CCN and joins to facilities and nursing_homes; rows are not filtered to them.
SELECT
  row_number() OVER (ORDER BY p."CMS Certification Number (CCN)", p."Penalty Date", p."Penalty Type", p."Fine ID", p."Payment Denial Start Date") AS id,
  p."CMS Certification Number (CCN)" AS facility_id,
  TRY_CAST(p."Penalty Date" AS DATE) AS penalty_date,
  CASE p."Penalty Type" WHEN 'Fine' THEN 'fine' WHEN 'Payment Denial' THEN 'payment_denial' END AS penalty_type,
  nullif(p."Fine ID", '') AS fine_id,
  TRY_CAST(p."Fine Amount" AS DOUBLE) AS fine_amount,
  TRY_CAST(p."Payment Denial Start Date" AS DATE) AS payment_denial_start_date,
  TRY_CAST(p."Payment Denial Length in Days" AS INTEGER) AS payment_denial_days,
  nullif(p."State", '') AS state
FROM read_csv('{{raw}}/risk/nh_penalties.csv', header = true, all_varchar = true) p
