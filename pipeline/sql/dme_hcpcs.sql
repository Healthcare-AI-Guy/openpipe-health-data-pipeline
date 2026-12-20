WITH used AS (
  SELECT hcpcs_code, year FROM read_parquet('{{parquet}}/dme_referrer_services.parquet')
  UNION
  SELECT hcpcs_code, year FROM read_parquet('{{parquet}}/dme_supplier_services.parquet')
), codes AS (
  SELECT left(line, 5) AS hcpcs_code,
    trim(substr(line, 92, 28)) AS short_description,
    strptime(substr(line, 269, 8), '%Y%m%d')::DATE AS added_date,
    strptime(substr(line, 277, 8), '%Y%m%d')::DATE AS action_date,
    strptime(nullif(trim(substr(line, 285, 8)), ''), '%Y%m%d')::DATE AS termination_date
  FROM read_csv('{{raw}}/hcpcs/2024.txt', header = false, columns = {'line': 'VARCHAR'}, delim = '\t', quote = '')
  WHERE substr(line, 6, 6) = '001003' AND regexp_full_match(left(line, 5), '[A-Z][0-9]{4}')
)
SELECT c.*, u.year FROM codes c JOIN used u USING (hcpcs_code)
WHERE u.year = {{year}} AND year(added_date) <= u.year AND (termination_date IS NULL OR year(termination_date) >= u.year)
