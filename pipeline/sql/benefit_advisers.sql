WITH agents AS (
  SELECT b.ACK_ID AS filing_id, 'A' AS schedule, b.FORM_ID AS contract_id, b.ROW_ORDER::INTEGER AS entry,
    b.INS_BROKER_NAME AS adviser, b.INS_BROKER_CODE AS service_code, a.INS_CARRIER_NAME AS carrier,
    CASE b.INS_BROKER_CODE WHEN '3' THEN 'insurance_broker' WHEN '4' THEN 'other_broker' WHEN '5' THEN 'third_party_administrator' END AS role,
    b.INS_BROKER_COMM_PD_AMT::BIGINT AS commission, b.INS_BROKER_FEES_PD_AMT::BIGINT AS fees
  FROM read_csv('{{raw}}/F_SCH_A_PART1_2024_latest.csv',all_varchar=true) b
  JOIN read_csv('{{raw}}/F_SCH_A_2024_latest.csv',all_varchar=true) a USING (ACK_ID,FORM_ID)
  WHERE b.INS_BROKER_CODE IN ('3','4','5') AND (WLFR_BNFT_HEALTH_IND='1' OR WLFR_BNFT_HMO_IND='1'
    OR WLFR_BNFT_PPO_IND='1' OR WLFR_BNFT_STOP_LOSS_IND='1')
  UNION ALL
  SELECT DISTINCT p.ACK_ID,'C',NULL,p.ROW_ORDER::INTEGER,p.PROVIDER_OTHER_NAME,c.SERVICE_CODE,NULL,
    CASE c.SERVICE_CODE WHEN '13' THEN 'contract_administrator' WHEN '22' THEN 'insurance_broker' END,NULL,NULL
  FROM read_csv('{{raw}}/F_SCH_C_PART1_ITEM2_2024_latest.csv',all_varchar=true) p
  JOIN read_csv('{{raw}}/F_SCH_C_PART1_ITEM2_CODES_2024_latest.csv',all_varchar=true) c USING(ACK_ID,ROW_ORDER)
  WHERE c.SERVICE_CODE IN ('13','22')
)
SELECT md5(to_json([filing_id,schedule,contract_id,entry::VARCHAR,service_code])) AS adviser_id, a.*
FROM agents a JOIN read_parquet('{{parquet}}/employer_health_plans.parquet') f USING(filing_id)
WHERE trim(adviser)<>''
