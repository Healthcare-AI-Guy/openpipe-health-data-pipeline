-- The executives, directors and promoters named on the latest filing of each offering in health_funding.
-- As filed: directors often sit on the board for an investor, and Form D does not say for whom. Addresses are left out.
SELECT h.offering_id, p.SEQ::SMALLINT AS person_seq, h.cik, h.company,
  nullif(trim(regexp_replace(concat_ws(' ', nullif(nullif(p.FIRSTNAME, 'N/A'), '-'), p.MIDDLENAME, p.LASTNAME), '\s+', ' ', 'g')), '') AS name,
  p.RELATIONSHIPS AS roles, nullif(trim(p.RELATIONSHIPCLARIFICATION), '') AS title, h.last_filed AS as_of
FROM read_parquet('{{raw}}/form_d_people.parquet') p JOIN read_parquet('{{parquet}}/health_funding.parquet') h ON h.latest_filing_id = p.ACCESSIONNUMBER
WHERE nullif(trim(concat(p.FIRSTNAME, p.LASTNAME)), '') IS NOT NULL
