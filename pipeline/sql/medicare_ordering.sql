-- CMS Order and Referring: who may order or certify each kind of Medicare service. One row per NPI. A handful of
-- NPIs are listed twice under two spellings or surnames: an order type counts when either row allows it.
-- CMS builds this list from the same yes/no that its opt-out file publishes, yet about 3,700 clinicians marked "no"
-- there are still listed here. `opt_out_conflict` marks them.
SELECT CAST("NPI" AS BIGINT) AS npi,
  max(nullif(trim("FIRST_NAME"), '')) AS first_name,
  max(nullif(trim("LAST_NAME"), '')) AS last_name,
  bool_or("PARTB" = 'Y') AS part_b,
  bool_or("DME" = 'Y') AS equipment,
  bool_or("HHA" = 'Y') AS home_health,
  bool_or("PMD" = 'Y') AS power_mobility,
  bool_or("HOSPICE" = 'Y') AS hospice,
  CAST("NPI" AS BIGINT) IN (SELECT npi FROM read_parquet('{{parquet}}/optouts.parquet') WHERE NOT can_order_and_refer) AS opt_out_conflict
FROM read_csv('{{raw}}/order_referring.csv', header = true, all_varchar = true)
WHERE valid_npi(TRY_CAST("NPI" AS BIGINT))
GROUP BY 1
