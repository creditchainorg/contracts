# Independent service milestones

The local exchange uses synthetic funds and disposable credentials. Do not connect it to a public network. Use Solidity 0.8.24 and Node 26. Install the locked dependencies in sdk/ts and build the SDK before installing sdk/mcp.

## Offer review

A service/1 commitment identifies the chain and genesis, contract, buyer, mandate, workflow, stage, attempt, eligible payees, exact price split, lease, slot, output specification and limits. The provider signs a raw 32-byte digest with the Ethereum personal message prefix. Use decimal strings for wei, UNIX seconds for timestamps and a new unpredictable bytes32 ID for each attempt. A capacity record's digest serves as the lease. Verify the provider's current slot reservation separately.

```ts
import { serviceOfferHash, previewService, prepareServiceOrder } from "@creditchain/agents";

const signature = await provider.signMessage({
  message: { raw: serviceOfferHash(policy, quote) },
});
const preview = await previewService(policy, [{ quote, signature }], nowSeconds);
// Only after explicit consent for the local brief and the approved mode.
const order = prepareServiceOrder(status, "buy");
```

The SDK request helper returns a plain object. Send it only to the same trusted loopback gateway that supplied the status. The local alternative uses mode "local". MCP service_offer_preview returns individual eligibility and rejection reasons without a signer or a wallet action. The preview does not allocate inventory or perform combined exposure checks. The existing build and invoice methods remain separate.

## Settlement and evidence

ServiceEscrow.fund accepts one or more allocations. The deposit must equal their exact summed reserve. Use the signed digest as terms. The contract fixes both limits at the first funded attempt of a buyer mandate. Every deposit permanently consumes principal. Pending quotes count against the gross purchase limit until a refund. Accepted prices continue to count. Each stage admits one active allocation and remains closed after payment. A refund reopens that stage under a fresh attempt ID. Individual and batch modes enforce identical rights and boundaries.

The buyer calls accept with the independently checked result digest strictly before expiry. Any account can refund at or after expiry. A rejecting recipient is credited instead of blocking siblings. Only that recipient can withdraw the credit to an available address. Check outstanding and totalClaims and reconcile terminal events and withdrawals before declaring closure. A funded obligation with a credit still owed does not establish final receipt of funds.

The contract enforces amounts, unique funded IDs and scoped stage ownership, expiry and buyer-only acceptance. Its ID namespace is per deployment. The private operator controls admission and the buyer verifies signatures, disclosure rights, output, fee allowance and canonical finality. IDs alone do not prevent deliberate front-running on a public mempool. Neither finality nor a signed quote establishes independent output correctness. This local protocol cannot authorize a deployment.

Run `forge test --offline` in market and `node --test test/service.ts` in sdk/ts. The separate SDK fixture supplements the standard SDK and MCP integration suites.

## Queue optimization

A buyer who already has a feasible plan can request an improvement from an authorized specialist. Keep source files, inputs and credentials on the buyer machine. Share only approved job identifiers, release and deadline offsets, eligible slots, dependency edges, duration estimates, critical flags and values. Pin a positive minimum gain, baseline, horizon, planning cutoff, verifier revision and disclosure policy before inviting offers.

```ts
import { queueSpec, previewQueue } from "@creditchain/agents";

const expectedSpec = queueSpec(approvedSpec);
const review = await previewQueue(policy, signedOffers, nowUnixSeconds, expectedSpec);
```

Both sides hash the same nonempty, ordinary JSON object. Sort object keys recursively, preserve array order and represent all numbers as safe integers. Use decimal strings for wei. The provider includes the result as `quote.outputSpec` inside its signed service/1 offer. The read-only MCP tool `queue_offer_preview` accepts the same policy, offers and buyer-supplied expectedSpec digest. It never needs job contents or a signing key.

Before spending, have the wallet recheck the complete current terms against the approved specification and all outstanding commitments. Use one allocation per queue order. Refresh the capacity lease, verify the chain and simulate the exact call. A preview cannot authorize spending, lock capacity or establish aggregate headroom. Recovery keeps the original rights. Refund from expiry and use a new ID for any replacement. A refund does not replenish a cumulative principal ceiling.

Validate every job exactly once, worker eligibility and nonoverlap, release and dependency times, critical completion times, weighted on-time improvement and freshness before acceptance. Recheck capacity before dispatch. A conforming plan can earn a fee even if the latest free plan is better. Escrow relies on buyer acceptance. An unavailable buyer may leave the provider uncompensated. Account for recipient credits until actually withdrawn. Laboratory transfers and single-host handoffs provide no evidence of customer demand or independent administration.
