-- AI-enabled medical devices the FDA has authorized for marketing, from the FDA's own list. One row per submission.
--
-- The list names the company and device but not where the company is, how the device was classed, or what happened next:
-- those come from the 510(k) file and the recall file by submission number. A recall can cite several submissions, so its
-- full lists are searched, and one recall event covering several models counts once.
--
-- reported_funding is a name match: cash the company reported raising on SEC Form D, set only when exactly one filer has
-- the same name. NULL means no match, not no funding.
WITH ai AS (
  SELECT upper(trim("Submission Number")) AS submission_number, strptime("Date of Final Decision", '%m/%d/%Y')::DATE AS decision_date,
    trim("Device") AS device_name, trim("Company") AS company, trim("Panel (Lead)") AS panel, upper(trim("Primary Product Code")) AS product_code
  FROM read_csv('{{raw}}/fda/ai_devices.csv', header = true, all_varchar = true)
),
recall AS (
  SELECT submission, count(DISTINCT event_id)::INTEGER AS recalls, max(event_date_initiated) AS latest_recall,
    min(CASE recall_class WHEN 'Class I' THEN 1 WHEN 'Class II' THEN 2 WHEN 'Class III' THEN 3 END) AS worst
  FROM (SELECT DISTINCT cfres_id, event_id, event_date_initiated, recall_class, unnest(string_split(concat_ws(',', k_numbers, pma_numbers), ',')) AS submission
    FROM read_parquet('{{parquet}}/fda_device_recalls.parquet'))
  WHERE submission <> '' GROUP BY submission
),
funding AS (
  SELECT name_key, any_value(cik) AS cik, sum(amount_sold) FILTER (WHERE NOT is_merger_or_exchange AND NOT amount_suspect) AS amount
  FROM (SELECT *, trim(regexp_replace(regexp_replace(upper(company), '[^A-Z0-9 ]', '', 'g'), '\s+(INC|INCORPORATED|CORP|CORPORATION|CO|COMPANY|LLC|LP|LTD)$', '')) AS name_key
    FROM read_parquet('{{parquet}}/health_funding.parquet'))
  GROUP BY name_key HAVING count(DISTINCT cik) = 1
)
SELECT ai.submission_number,
  CASE WHEN ai.submission_number LIKE 'K%' THEN '510(k)' WHEN ai.submission_number LIKE 'DEN%' THEN 'De Novo' WHEN ai.submission_number LIKE 'P%' THEN 'PMA' ELSE 'Other' END AS pathway,
  ai.decision_date, ai.device_name, ai.company, ai.panel, ai.product_code, k.device_class, k.city, k.state, k.country_code,
  coalesce(recall.recalls, 0) AS recalls, recall.latest_recall,
  CASE recall.worst WHEN 1 THEN 'Class I' WHEN 2 THEN 'Class II' WHEN 3 THEN 'Class III' END AS worst_recall_class,
  funding.cik AS funding_cik, funding.amount AS reported_funding
FROM ai
LEFT JOIN read_parquet('{{parquet}}/fda_device_510k.parquet') k ON k.k_number = ai.submission_number
LEFT JOIN recall ON recall.submission = ai.submission_number
LEFT JOIN funding ON funding.name_key = trim(regexp_replace(regexp_replace(upper(ai.company), '[^A-Z0-9 ]', '', 'g'), '\s+(INC|INCORPORATED|CORP|CORPORATION|CO|COMPANY|LLC|LP|LTD)$', ''))
