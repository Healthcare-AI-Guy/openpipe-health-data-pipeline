-- FDA Medical Device Recalls enriched with FDA Enforcement Report severity (Class I/II/III).
-- Joins openFDA device/recall (k_number, product_code, FEI, root cause) to device/enforcement
-- (recall classification Class I/II/III, voluntary/mandated, report date) by recall_number / event_id.
WITH enf_by_num AS (
  SELECT
    upper(trim(recall_number)) AS recall_number,
    arg_max(nullif(trim(classification), ''), coalesce(TRY_STRPTIME(report_date, '%Y%m%d')::DATE, DATE '1900-01-01')) AS recall_class,
    arg_max(nullif(trim(voluntary_mandated), ''), coalesce(TRY_STRPTIME(report_date, '%Y%m%d')::DATE, DATE '1900-01-01')) AS voluntary_mandated,
    max(TRY_STRPTIME(report_date, '%Y%m%d')::DATE) AS report_date
  FROM read_ndjson('{{raw}}/fda/device_enforcement.ndjson')
  WHERE nullif(trim(recall_number), '') IS NOT NULL
  GROUP BY 1
),
enf_by_event AS (
  SELECT
    trim(event_id) AS event_id,
    arg_max(nullif(trim(classification), ''), coalesce(TRY_STRPTIME(report_date, '%Y%m%d')::DATE, DATE '1900-01-01')) AS recall_class,
    arg_max(nullif(trim(voluntary_mandated), ''), coalesce(TRY_STRPTIME(report_date, '%Y%m%d')::DATE, DATE '1900-01-01')) AS voluntary_mandated,
    max(TRY_STRPTIME(report_date, '%Y%m%d')::DATE) AS report_date
  FROM read_ndjson('{{raw}}/fda/device_enforcement.ndjson')
  WHERE nullif(trim(event_id), '') IS NOT NULL
  GROUP BY 1
)
SELECT
  trim(r.cfres_id) AS cfres_id,
  nullif(upper(trim(r.product_res_number)), '') AS recall_number,
  nullif(trim(r.res_event_number), '') AS event_id,
  coalesce(en.recall_class, ee.recall_class) AS recall_class,
  nullif(trim(r.recall_status), '') AS recall_status,
  coalesce(en.voluntary_mandated, ee.voluntary_mandated) AS voluntary_mandated,
  nullif(trim(r.recalling_firm), '') AS recalling_firm,
  nullif(trim(r.firm_fei_number), '') AS fei_number,
  nullif(upper(regexp_replace(trim(coalesce(r.product_code, '')), '-+$', '')), '') AS product_code,
  nullif(upper(trim(r.k_number)), '') AS k_number,
  nullif(upper(trim(r.pma_number)), '') AS pma_number,
  -- Every 510(k) and PMA the recall cites, comma-separated (k_number / pma_number hold the first).
  nullif(upper(regexp_replace(coalesce(r.k_numbers, ''), '\s+', '', 'g')), '') AS k_numbers,
  nullif(upper(regexp_replace(coalesce(r.pma_numbers, ''), '\s+', '', 'g')), '') AS pma_numbers,
  nullif(trim(r.device_name), '') AS device_name,
  nullif(trim(r.device_class), '') AS device_class,
  nullif(trim(r.medical_specialty_description), '') AS medical_specialty,
  nullif(trim(r.product_description), '') AS product_description,
  nullif(trim(r.reason_for_recall), '') AS reason_for_recall,
  nullif(trim(r.root_cause_description), '') AS root_cause,
  TRY_CAST(r.event_date_initiated AS DATE) AS event_date_initiated,
  TRY_CAST(r.event_date_posted AS DATE) AS event_date_posted,
  TRY_CAST(r.event_date_terminated AS DATE) AS event_date_terminated,
  coalesce(en.report_date, ee.report_date) AS report_date,
  nullif(trim(r.product_quantity), '') AS product_quantity,
  nullif(trim(r.distribution_pattern), '') AS distribution_pattern,
  nullif(trim(r.city), '') AS city,
  CASE WHEN length(trim(coalesce(r.state, ''))) = 2 AND upper(trim(r.state)) ~ '^[A-Z]{2}$' THEN upper(trim(r.state)) END AS state,
  CASE
    WHEN length(regexp_replace(coalesce(r.postal_code, ''), '[^0-9]', '', 'g')) >= 5
    THEN left(regexp_replace(r.postal_code, '[^0-9]', '', 'g'), 5)
  END AS zip5
FROM read_ndjson('{{raw}}/fda/device_recalls.ndjson') r
LEFT JOIN enf_by_num en ON en.recall_number = upper(trim(r.product_res_number))
LEFT JOIN enf_by_event ee ON ee.event_id = trim(r.res_event_number)
WHERE nullif(trim(r.cfres_id), '') IS NOT NULL
QUALIFY row_number() OVER (PARTITION BY trim(r.cfres_id) ORDER BY TRY_CAST(r.event_date_posted AS DATE) DESC NULLS LAST, r.product_res_number NULLS LAST) = 1
