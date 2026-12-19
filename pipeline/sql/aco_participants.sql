-- Medicare Shared Savings Program ACO participants: the legal business name of every participant (a billing TIN:
-- a practice, a hospital, a clinic) in each ACO for the current performance year.
-- CMS publishes names only: no TIN and no NPI. group_pac_id is our link to `groups`, made only when the name,
-- compared without case or punctuation, equals exactly one group practice located in one of the ACO's service-area
-- states. Anything ambiguous stays NULL.
WITH par AS (
  SELECT trim("ACO_ID") AS aco_id, trim("Par_LBN") AS participant_name, any_value("ACO_Service_Area") AS service_area, count(*) AS entries
  FROM read_csv('{{raw}}/aco_participants.csv', header = true, all_varchar = true)
  WHERE trim("Par_LBN") <> ''
  GROUP BY 1, 2
),
keyed AS (
  SELECT *, trim(regexp_replace(regexp_replace(upper(replace(participant_name, '&', ' AND ')), '[^A-Z0-9 ]', ' ', 'g'), ' +', ' ', 'g')) AS k,
    list_transform(string_split(service_area, ','), lambda s: trim(s)) AS states
  FROM par
),
grp AS (
  SELECT group_pac_id, state, trim(regexp_replace(regexp_replace(upper(replace(name, '&', ' AND ')), '[^A-Z0-9 ]', ' ', 'g'), ' +', ' ', 'g')) AS k
  FROM read_parquet('{{parquet}}/groups.parquet')
),
cand AS (
  SELECT p.aco_id, p.participant_name, min(g.group_pac_id) AS group_pac_id, count(DISTINCT g.group_pac_id) AS n
  FROM keyed p JOIN grp g ON g.k = p.k AND list_contains(p.states, g.state)
  GROUP BY 1, 2
)
SELECT
  row_number() OVER (ORDER BY p.aco_id, p.participant_name) AS id,
  p.aco_id,
  p.participant_name,
  CAST(p.entries AS INTEGER) AS entries,
  CASE WHEN c.n = 1 THEN c.group_pac_id END AS group_pac_id
FROM keyed p
LEFT JOIN cand c ON c.aco_id = p.aco_id AND c.participant_name = p.participant_name
