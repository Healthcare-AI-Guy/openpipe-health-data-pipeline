-- NPPES lists up to 15 taxonomy codes per NPI. One row per active NPI and distinct code. `providers` keeps only the
-- primary one, chosen by the same rule as is_primary here. A code repeated for several state licenses is one row.
WITH tax AS (
  SELECT "Code" AS code, trim("Classification") AS classification, nullif(trim("Specialization"), '') AS specialization
  FROM read_csv('{{raw}}/nucc_taxonomy.csv', header = true, all_varchar = true)
), src AS (
  SELECT CAST("NPI" AS BIGINT) AS npi, {{primary_taxonomy}} AS primary_code, unnest([
    {'position': 1, 'code': "Healthcare Provider Taxonomy Code_1"},
    {'position': 2, 'code': "Healthcare Provider Taxonomy Code_2"},
    {'position': 3, 'code': "Healthcare Provider Taxonomy Code_3"},
    {'position': 4, 'code': "Healthcare Provider Taxonomy Code_4"},
    {'position': 5, 'code': "Healthcare Provider Taxonomy Code_5"},
    {'position': 6, 'code': "Healthcare Provider Taxonomy Code_6"},
    {'position': 7, 'code': "Healthcare Provider Taxonomy Code_7"},
    {'position': 8, 'code': "Healthcare Provider Taxonomy Code_8"},
    {'position': 9, 'code': "Healthcare Provider Taxonomy Code_9"},
    {'position': 10, 'code': "Healthcare Provider Taxonomy Code_10"},
    {'position': 11, 'code': "Healthcare Provider Taxonomy Code_11"},
    {'position': 12, 'code': "Healthcare Provider Taxonomy Code_12"},
    {'position': 13, 'code': "Healthcare Provider Taxonomy Code_13"},
    {'position': 14, 'code': "Healthcare Provider Taxonomy Code_14"},
    {'position': 15, 'code': "Healthcare Provider Taxonomy Code_15"}
  ]) AS slot
  FROM read_csv('{{raw}}/nppes/npidata.csv', header = true, all_varchar = true)
  WHERE "Entity Type Code" IN ('1', '2') -- blank = deactivated NPI
), codes AS (
  SELECT npi, slot.code AS taxonomy_code, bool_or(slot.code = primary_code) AS is_primary, min(slot.position)::SMALLINT AS position
  FROM src WHERE slot.code <> ''
  GROUP BY 1, 2
)
SELECT npi, taxonomy_code, classification AS specialty, specialization AS subspecialty, is_primary, position
FROM codes LEFT JOIN tax ON tax.code = taxonomy_code
