-- Tax-exempt bond issues reported in Schedule K Part I of each nonprofit hospital filer's latest Form 990.
-- Bonds are re-reported every year until retired, so only the latest filing is kept.
-- Every member of an obligated group reports the same issue, so one issue can appear under several EINs.
-- issue_key identifies the issue (CUSIP, else issuer + date + price) and counts_once is true on exactly one
-- report of it: the reporter with the largest revenue (the parent, usually). Totals across organisations
-- use WHERE counts_once; one organisation's own list uses every row.
-- The issuer is usually a state or local financing authority issuing on the hospital's behalf.
WITH b AS (
  SELECT
    b.*,
    coalesce(nullif(regexp_replace(upper(b.cusip), '[^A-Z0-9]', '', 'g'), ''),
             upper(coalesce(b.issuer, '')) || '|' || coalesce(CAST(b.issue_date AS VARCHAR), '') || '|' || coalesce(CAST(b.issue_price AS VARCHAR), '')) AS issue_key,
    h.revenue
  FROM read_parquet('{{raw}}/irs990/hospital_990_bonds.parquet') b
  LEFT JOIN read_parquet('{{raw}}/irs990/hospital_990.parquet') h ON h.ein = b.ein AND h.tax_year = b.tax_year
)
SELECT
  ein,
  CAST(tax_year AS SMALLINT) AS tax_year,
  row_key AS source_row,
  issue_key,
  row_number() OVER (PARTITION BY issue_key ORDER BY revenue DESC NULLS LAST, ein, row_key) = 1 AS counts_once,
  issuer,
  issuer_ein,
  cusip,
  issue_date,
  issue_price,
  purpose,
  defeased,
  on_behalf_of_issuer,
  pooled
FROM b
