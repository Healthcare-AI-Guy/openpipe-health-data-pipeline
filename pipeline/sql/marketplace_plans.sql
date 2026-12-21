WITH plans AS (
  SELECT DISTINCT BusinessYear::SMALLINT AS year, StateCode AS state, IssuerId AS issuer_id,
    IssuerMarketPlaceMarketingName AS issuer_name, StandardComponentId AS plan_id,
    PlanMarketingName AS plan_name, NetworkId AS network_id, MetalLevel AS metal_level,
    PlanType AS plan_type, DentalOnlyPlan='Yes' AS dental_only
  FROM read_csv(['{{raw}}/2025-plan-attributes-puf.csv', '{{raw}}/plan-attributes-puf.csv', '{{raw}}/2027-plan-attributes-puf.csv'], all_varchar=true, union_by_name=true)
  WHERE BusinessYear IN ('2025','2026','2027') AND QHPNonQHPTypeId IN ('Both','On the Exchange') AND MarketCoverage='Individual'
)
SELECT p.*, n.NetworkName AS network_name, n.NetworkURL AS network_url
FROM plans p JOIN read_csv(['{{raw}}/2025-network-puf.csv', '{{raw}}/network-puf.csv', '{{raw}}/2027-network-puf.csv'], all_varchar=true, union_by_name=true) n
  ON p.issuer_id=n.IssuerId AND p.network_id=n.NetworkId AND p.year=n.BusinessYear::SMALLINT AND p.state=n.StateCode
