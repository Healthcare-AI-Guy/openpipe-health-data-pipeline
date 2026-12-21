WITH offices AS (
  SELECT DISTINCT group_pac_id, zip5, state, phone, regexp_replace(upper(address1), '[^A-Z0-9]', '', 'g') AS street
  FROM read_parquet('{{parquet}}/clinician_locations.parquet')
  WHERE group_pac_id IS NOT NULL AND length(phone)=10 AND phone <> '0000000000' AND length(trim(address1))>4
), matches AS (
  SELECT l.clia_number, o.group_pac_id, l.zip5
  FROM read_parquet('{{parquet}}/clinical_labs.parquet') l JOIN offices o USING (zip5,state,phone)
  WHERE l.lab_type='physician_office' AND regexp_replace(upper(l.address1), '[^A-Z0-9]', '', 'g')=o.street
  QUALIFY count(*) OVER (PARTITION BY l.clia_number)=1
)
SELECT m.clia_number, m.group_pac_id, m.zip5
FROM matches m JOIN read_parquet('{{parquet}}/groups.parquet') g USING(group_pac_id)
