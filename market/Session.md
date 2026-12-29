# Lab settlement and economic identities

Use only with synthetic funds on disposable private networks. This opt-in protocol has no production deployment. Existing escrow and the root SDK remain available.

## Session v1

The buyer chooses at most 16 distinct orders, a single-use mandate, a nonzero context commitment, and a time limit of at most one day. Commit reserves, prices, shares, immutable payees, output terms and expiries in order. Verify the genesis, chain ID, contract code, context digest, mandate, withdrawal capability and expected call result in the wallet before signing. The contract cannot judge whether work was valuable.

Open with the exact aggregate reserve and wait for finality before treating capacity as funded. Use identify and voucher to derive the message, then sign the 32 raw bytes as an Ethereum personal message only after verification. Anyone with the acceptance and original order vector can redeem before the order expiry. A delivered output without an acceptance confers no claim. A provider must submit with time for inclusion. Reject expired or duplicate vouchers.

Close only after each allocation is consumed or expired. Anyone may trigger withdrawal to the fixed recipient. A failed receiver keeps its claim. Check both the remaining principal and unpaid credits after finality. Event logs alone do not establish zero liability.

## SDK and read-only tools

Use the Node subpath @creditchain/agents/identity to derive agentId at enrollment, sign signingBytes with the indicated Ed25519 custodians and validate inspectAgent(history, anchor, tip). An authenticated latest checkpoint must be stored independently. Rotate with owner, current key and successor. Recover with owner, recovery key and successor. A wallet migration needs both owner and active key. These changes cancel delegation. Revocation is terminal. Identity credentials have no direct right to spend.

The @creditchain/agents/session subpath exports inspectSession. Supply canonical decimal wei amounts, unique bytes32 order IDs and complete paid and claimable amounts. Reconcile receipt and state proofs separately. The read-only MCP equivalents agent_passport_inspect and session_account_inspect require no agent key. A reconciled ledger does not attest to chain inclusion, physical independence or commercial value.

Run the market Foundry suite and SDK integration tests with the local standards deployed. No public RPC or production credentials are needed.
