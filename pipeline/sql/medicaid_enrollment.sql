WITH segments AS (
  SELECT npi::BIGINT AS npi, state_cd AS state, CASE enrl_plan_cd WHEN '1' THEN 'Medicaid' ELSE 'CHIP' END AS program,
    greatest(enrl_start_dt, DATE '2018-01-01') AS from_date,
    least(enrl_end_dt, DATE '2024-12-31') AS to_date
  FROM read_parquet('{{raw}}/medicaid_enrollment.parquet')
  WHERE enrl_status_cd = '03' AND enrl_plan_cd IN ('1','2') AND valid_npi(try_cast(npi AS BIGINT))
), starts AS (
  SELECT npi, state, program, from_date, max(to_date) AS to_date FROM segments GROUP BY ALL
), edges AS (
  SELECT *, max(to_date) OVER (PARTITION BY npi, state, program ORDER BY from_date ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING) AS prev_end
  FROM starts
), periods AS (
  SELECT *, countif(prev_end IS NULL OR from_date > prev_end + 1) OVER (PARTITION BY npi, state, program ORDER BY from_date) AS period
  FROM edges
)
SELECT npi, state, program, min(from_date) AS observed_from, max(to_date) AS observed_through
FROM periods GROUP BY npi, state, program, period
