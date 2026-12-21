WITH filings AS (
  SELECT ACK_ID AS filing_id, FORM_PLAN_YEAR_BEGIN_DATE::DATE AS plan_start, FORM_TAX_PRD::DATE AS plan_end,
    SPONS_DFE_EIN AS sponsor_ein, SPONSOR_DFE_NAME AS sponsor, SPONS_DFE_MAIL_US_STATE AS state,
    SPONS_DFE_PN AS plan_number, PLAN_NAME AS plan_name,
    try_cast(TOT_PARTCP_BOY_CNT AS BIGINT) AS participants,
    CASE WHEN ADMIN_NAME_SAME_SPON_IND='1' THEN SPONSOR_DFE_NAME ELSE ADMIN_NAME END AS administrator,
    BENEFIT_INSURANCE_IND='1' AS insurance, BENEFIT_TRUST_IND='1' AS trust,
    BENEFIT_GEN_ASSET_IND='1' AS general_assets, DATE_RECEIVED::DATE AS received
  FROM read_csv('{{raw}}/f_5500_2024_latest.csv', all_varchar=true)
  WHERE contains(TYPE_WELFARE_BNFT_CODE,'4A') AND year(FORM_PLAN_YEAR_BEGIN_DATE::DATE)=2024
    AND regexp_full_match(SPONS_DFE_EIN,'[0-9]{9}') AND SPONS_DFE_PN IS NOT NULL
  QUALIFY row_number() OVER (PARTITION BY SPONS_DFE_EIN, SPONS_DFE_PN, FORM_PLAN_YEAR_BEGIN_DATE ORDER BY DATE_RECEIVED DESC, AMENDED_IND DESC, ACK_ID DESC)=1
)
SELECT *, CASE
  WHEN (trust OR general_assets) AND insurance THEN 'mixed'
  WHEN (trust OR general_assets) AND NOT coalesce(insurance,false) THEN 'trust_or_general_assets'
  WHEN insurance THEN 'insured_only_reported'
  ELSE 'unknown' END AS benefit_arrangement
FROM filings
