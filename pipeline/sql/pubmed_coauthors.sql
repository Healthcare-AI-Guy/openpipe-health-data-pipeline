WITH states AS (
  SELECT unnest(string_split('AL AK AZ AR CA CO CT DE DC FL GA HI ID IL IN IA KS KY LA ME MD MA MI MN MS MO MT NE NV NH NJ NM NY NC ND OH OK OR PA RI SC SD TN TX UT VT VA WA WV WI WY PR', ' ')) AS state,
    unnest(string_split('ALABAMA|ALASKA|ARIZONA|ARKANSAS|CALIFORNIA|COLORADO|CONNECTICUT|DELAWARE|DISTRICT OF COLUMBIA|FLORIDA|GEORGIA|HAWAII|IDAHO|ILLINOIS|INDIANA|IOWA|KANSAS|KENTUCKY|LOUISIANA|MAINE|MARYLAND|MASSACHUSETTS|MICHIGAN|MINNESOTA|MISSISSIPPI|MISSOURI|MONTANA|NEBRASKA|NEVADA|NEW HAMPSHIRE|NEW JERSEY|NEW MEXICO|NEW YORK|NORTH CAROLINA|NORTH DAKOTA|OHIO|OKLAHOMA|OREGON|PENNSYLVANIA|RHODE ISLAND|SOUTH CAROLINA|SOUTH DAKOTA|TENNESSEE|TEXAS|UTAH|VERMONT|VIRGINIA|WASHINGTON|WEST VIRGINIA|WISCONSIN|WYOMING|PUERTO RICO', '|')) AS full_state
), matches AS (
  SELECT DISTINCT a.pmid, a.journal, p.npi, p.first_name, p.last_name
  FROM read_json('{{raw}}/pubmed_authors.json', columns={pmid:'VARCHAR', journal:'VARCHAR', first:'VARCHAR', last:'VARCHAR', affiliation:'VARCHAR'}) a
  JOIN read_parquet('{{parquet}}/providers.parquet') p ON upper(a.first) = p.first_name AND upper(a.last) = p.last_name
  JOIN states s ON s.state = p.state
  WHERE p.entity_type = 'I' AND length(a.first) > 1 AND length(p.city) > 1
    AND regexp_matches(upper(a.affiliation), '(^|, )' || regexp_escape(p.city) || ', (' || s.state || '|' || s.full_state || ')([^A-Z]|$)')
), authors AS (
  SELECT * FROM matches QUALIFY count(*) OVER (PARTITION BY pmid, first_name, last_name) = 1
)
SELECT a.pmid, a.journal, a.npi, b.npi AS coauthor_npi
FROM authors a JOIN authors b ON a.pmid = b.pmid AND a.npi < b.npi
