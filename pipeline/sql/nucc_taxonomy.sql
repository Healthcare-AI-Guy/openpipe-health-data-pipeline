-- NUCC Health Care Provider Taxonomy Code Set (v26.1).
-- Reference table decoding every 10-character taxonomy_code in providers.taxonomy_code into
-- its official grouping, classification, specialization, section, and clinical definition.
SELECT
  trim("Code") AS taxonomy_code,
  nullif(trim("Grouping"), '') AS grouping,
  nullif(trim("Classification"), '') AS classification,
  nullif(trim("Specialization"), '') AS specialization,
  nullif(trim("Display Name"), '') AS display_name,
  nullif(trim("Section"), '') AS section,
  nullif(trim("Definition"), '') AS definition,
  nullif(trim("Notes"), '') AS notes
FROM read_csv('{{raw}}/nucc_taxonomy.csv', header = true, all_varchar = true, delim = ',', quote = '"', escape = '"')
WHERE length(trim("Code")) = 10
