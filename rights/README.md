# FundedRight v1

This laboratory escrow uses synthetic test assets. It is a separate interface from the service escrow and session contracts. Existing authorizations have no meaning here.

Run `forge test --offline` from this directory with solc 0.8.24 available. Run `node --test inspection.test.ts` with Node 26 for the SDK controls. Foundry compiles using Cancun and the IR pipeline. No deployment is required for the tests.

## Scope

A buyer funds two milestones. The agreement commitment identifies the actual scope and work. The identifier is the hash of the version, chain, contract, buyer and agreement. The buyer and a separate reviewer attest each completed output. The review signs the personal-message digest returned by `reviewHash`. The agreement has fixed payees, principal, expiry, delay and transfer permission. Unverified work earns no right. A recorded output alone cannot prove a real delivery. The consuming application must independently reconstruct the agreed work before approving.

An accepted first delivery creates a future payment. Only during its allowed interval may the enterprise sell it once. The original enterprise signs the digest from `saleHash`, binding the exact funded terms, accepted output, maturity, provider, price and deadline. A provider must submit its own transaction with that exact amount. The proceeds go immediately to the enterprise. Failed transfers roll back the state change. The contract excludes buyer, enterprise and reviewer from buying. The signing policy must additionally bind independent supplier identities, work checks, budgets and finality. The contract does not know off-chain suppliers, administrators or their spending authority.

The second delivery is always paid to the enterprise. After maturity, only the current holder may collect the first payment. If the recipient cannot receive payment the claim remains backed. A missed second delivery permits a refund of only the unearned amount after expiry. The buyer can challenge the first acceptance once before maturity. A challenge suspends settlement until the designated reviewer documents clearance. There is no unilateral fallback or holder replacement if the reviewer or holder disappears permanently. Disputed or inaccessible assets can remain locked. Production custody, arbitration, eligibility and indefinite key loss are outside this lab.

## Read-only inspection

The TypeScript SDK exports `inspectFundedRight` from `@creditchain/agents/capital`. The read-only MCP tool `funded_right_inspect` takes the same fields. Supply the immutable beneficiary identities and a finalized snapshot from a trusted source. Values ending in Wei are nonnegative canonical decimal strings. Times are integer seconds. The supplied funding amount includes both milestones. The remaining amount is the project-specific obligation still held by escrow. Sale proceeds are a transfer between the financier and enterprise and never added to the buyer's charge.

Inspection checks unsigned accounting facts. It grants no authority, sends no transaction and does not authenticate a supplied receipt. Verify the funding history, approved identities, output roots, assignment, state commitments and canonical collection separately. Use a unique buyer and agreement scope within a trusted installation and a fresh set of test identities on reinitialization.
