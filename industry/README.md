# Industry escrow

This isolated research contract handles one accepted prior right and one prepaid subsequent order per registered case. The registration fixes the customer, enterprise, financier, supplier, service provider and independent reviewer roles. A transfer of the original right must respect consent, eligibility and maturity. Accepted service releases the purchase price. A rejected or timed-out service supports a customer refund. Failure on the new order does not reverse a valid assignment.

The test campaign uses synthetic units of 10^12 wei. It includes an assignment for 930 against a claim of 1,000, lawful collection at face value, and an invalid delivery. The controlled buyer and enterprise use explicit approvals. The verifier checks finalized state and reconciles gas separately. The contract does not authenticate real-world performance or independent administration.

Run forge test --offline in this directory with Solidity 0.8.24 installed. Run node test/industry.offline.ts in each installed sdk/ts and sdk/mcp directory. The TypeScript inspection APIs price exact integer terms, validate task commitments and inspect ownership flags. The industry_order_preview MCP operation is read-only. It cannot grant custody or submit a transaction.

This is a local laboratory component. There is no deployment action.
