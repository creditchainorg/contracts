# Local procurement reference

Run `forge test --offline` from this directory with Solidity 0.8.24 installed. The example uses Cancun, 200 optimizer runs, IR compilation and no CBOR suffix. It is a local research fixture with synthetic funds. No production address or independent security audit is supplied.

## Before booking

Use the additive TypeScript SDK exports `planPurchase` and `cacheIdentity` or the read-only MCP tool `procurement_preview`. The preview accepts a job, offers, outstanding reservations in wei and elapsed milliseconds. It needs no agent key and sends no transaction. Give the planner an authenticated provider list and a new job ID scoped to the deployment. The caller must independently validate cache contents, current capacity and quote signatures.

Use an eligible local cache first when it has a valid binding and a verified output. Prefer local work when capacity permits. A purchase requires a separate wallet decision. Simulate the exact transaction and recheck deployment, signer, aggregate reservations, counterparty, expiry, gas ceiling and payment immediately before signing. A preview alone grants no authority. Existing mandate tools retain their original interfaces.

## Settlement evidence

The price cap is 0.01 synthetic CCC and the refundable escrow deposit is 0.02. Report locked capital separately from price and gas. The helper receives part of the provider's gross, never a second buyer charge. Check that provider net plus helper share plus return equals the deposit. Verify the signed report and acceptance against a canonical receipt and finalized payload before treating the purchase as final. If the deadline passes, the refund is permissionless. Verify a single terminal state and zero residual escrow.

Each group needs independent local validator keys, a matching genesis fingerprint and retained slashing protection. Require a connected, synchronized node with a common finalized ancestor before resuming duties. Four groups on one host demonstrate process isolation only. Keep private keys, node secrets, receipt archives and model prompts out of public repositories.

