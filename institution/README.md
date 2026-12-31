# One research order through operator succession

Use a private DevStation test network with synthetic balances only. The contract holds 1,000 micro-CCC, each worth 10^12 synthetic wei in this lab. Founder and successor have no authority to redirect a beneficiary. The buyer can vest two claims worth 120 and 180. At expiry the remaining 700 returns to the buyer. Before vesting the full 1,000 can return at expiry. Each earned claim remains independently callable even after the contingent balance leaves. The deadline is a chain-time threshold. It cannot guarantee any wall-clock payment while the network is unavailable.

Two distinct continuing seats out of three, the affected buyer and an accepting candidate sign the same generation-7 proposal over the agreed evidence checkpoint. The first valid activation advances the operator to generation 8. Any further transfer requires a separate arrangement. The immutable roles, order, chain, deployment, network scope and deadline bind consent. The buyer alone authenticates the final result, which always pays the originally named fulfiller. Checkpoint completeness and engineering quality require the separate off-chain review. The contract neither authenticates external control nor infers customer approval from a deadline.

The public retry paths use Refused events for a stale command or a duplicate disposition. Inspect the event and resulting state, since transaction success alone cannot establish acceptance. The contract rejects invalid approvals and other malformed requests. Rejected attempts can still cost gas. An uncooperative beneficiary contract can block payment to itself. Unsolicited excess funds are outside the synthetic experiment. There is no administrator recovery path or public deployment tooling.

Run the tests locally with preinstalled Foundry and Solidity 0.8.24.

~~~sh
cd institution
forge test --offline
~~~

The conservation invariant explores reordered withdrawals, expiration and retries. Independent campaign evidence covers both private finality and application proof reconstruction.
