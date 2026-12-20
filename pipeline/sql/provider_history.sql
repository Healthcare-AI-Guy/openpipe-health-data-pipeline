WITH names AS (
  SELECT npi, year, entity_type, first_name, last_org_name, 'medicare' AS source
  FROM read_parquet('{{parquet}}/medicare_provider.parquet')
  UNION ALL
  SELECT "Prscrbr_NPI"::BIGINT, {{year}}::SMALLINT, "Prscrbr_Ent_Cd",
    nullif(trim("Prscrbr_First_Name"), ''), nullif(trim("Prscrbr_Last_Org_Name"), ''), 'partd'
  FROM read_csv('{{raw}}/partd_provider.csv', header = true, all_varchar = true)
  UNION ALL
  SELECT npi, year, entity_type, first_name, last_org_name, 'referrer' FROM read_parquet('{{parquet}}/dme_referrers.parquet')
  UNION ALL
  SELECT npi, year, entity_type, first_name, last_org_name, 'supplier' FROM read_parquet('{{parquet}}/dme_suppliers.parquet')
), labels AS (
  SELECT npi, year, entity_type, source, nullif(concat_ws(' ', first_name, last_org_name), '') AS label FROM names
)
SELECT npi, year, entity_type,
  max(label) FILTER (source = 'medicare') AS medicare_name,
  max(label) FILTER (source = 'partd') AS partd_name,
  max(label) FILTER (source = 'referrer') AS dme_referrer_name,
  max(label) FILTER (source = 'supplier') AS dme_supplier_name,
  min(label) <> max(label) AS name_conflict
FROM labels GROUP BY npi, year, entity_type
