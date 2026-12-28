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
