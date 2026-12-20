SELECT ein, tax_year, object_id, form, amended, has_schedule_h
FROM read_parquet('{{raw}}/irs990/hospital_990_filings.parquet')
