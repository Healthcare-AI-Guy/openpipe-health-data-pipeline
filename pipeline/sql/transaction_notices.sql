WITH rows AS (
  SELECT CASE parse_filename(filename) WHEN 'california_mcn.html' THEN 'CA' WHEN 'massachusetts_mcn.html' THEN 'MA' ELSE 'OR' END AS state,
    unnest(regexp_extract_all(content, '(?is)<tr[^>]*>.*?</tr>')) AS html
  FROM read_text(['{{raw}}/oregon_transactions.html', '{{raw}}/california_mcn.html', '{{raw}}/massachusetts_mcn.html'])
), fields AS (
  SELECT state, regexp_extract_all(html, '(?is)<td[^>]*>(.*?)</td>',1) AS cells,
    regexp_extract(html, 'href="([^"]+)"', 1) AS link
  FROM rows
), parsed AS (
  SELECT state, list_transform(cells, lambda c: trim(regexp_replace(regexp_replace(
    replace(replace(replace(replace(replace(c,'&amp;','&'),'&#160;',' '),'&nbsp;',' '),'&#8217;','’'),'<br>',CASE WHEN state='MA' THEN ' / ' ELSE ' ' END),
    '<[^>]*>', '', 'g'), '\s+', ' ', 'g'))) AS parts, link
  FROM fields
)
SELECT 'OR-' || left(parts[1],3) AS notice_id, state,
  trim(regexp_replace(substr(parts[1],4), '[- ]*Archived webpage.*$', '')) AS transaction_name,
  parts[2] AS review_type, parts[3] AS status, NULL::DATE AS submitted,
  CASE WHEN starts_with(link,'/') THEN 'https://www.oregon.gov' || link ELSE nullif(link,'') END AS notice_url
FROM parsed WHERE state='OR' AND regexp_matches(parts[1],'^[0-9]{3}') AND len(parts)=3
UNION ALL
SELECT state || '-' || md5(link), state, parts[1], parts[2], nullif(parts[4],''),
  strptime(regexp_replace(parts[3], '([a-z])([0-9])', '\1 \2'), '%B %d, %Y')::DATE,
  CASE WHEN starts_with(link,'/') THEN 'https://masshpc.gov' || link ELSE link END
FROM parsed WHERE state IN ('CA','MA') AND len(parts)=4
