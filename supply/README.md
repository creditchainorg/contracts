# OutcomeEscrow

This fixed-price research contract settles four synthetic product outcomes with a common team on an isolated network. There is no public deployment or real asset support. Compile with Solidity 0.8.24 and run `forge test --offline` here. One unit is 10¹² wei. The price table is a controlled fixture.

## Flow and trust

1. The buyer escrows 1,760 for a team outcome or 1,790 for an integrated release. Group operations require a shared mandate with at most four distinct keys. A transaction cannot silently increase its own limit.
2. For team work, B independently pays C 100 for the dependency. That transfer remains earned across rejection or substitution.
3. Buyer and reviewer each authorize the exact delivery commitment under the deployment, chain, isolated validator set, order, decision and deadline. The prime submits both approvals and pays the reviewer 120. Team orders also pay A 620 and standby 30. The base route pays B 480. Replacement cancels that unearned payment and pays standby another 525. Rejection leaves only the earned costs in place.
4. The caller pays the relay fee. The contract takes no fee from the price or any other order. A valid shared group closes as one atomic unit. A repeated or invalid item reverts the group. A third party can resubmit a valid subset. The buyer can opt out before inclusion.
5. Anyone can execute the individual exit with just the order ID. After adjudication the price goes to the prime for an accepted outcome and to the buyer on rejection. After expiry an unadjudicated order returns the price. A stalled relay cannot undo an earned claim. Individual settlement remains available after expiry.

The intended participants are responsive signing accounts that can receive the native currency. A recipient that refuses payment can block its own direct close. This fixed laboratory design has no external dispute arbiter, arbitrary-token support or callback recovery. The deployment sets the maximum wait, at most one hour from installation. Authority over rights and contracts is separate from the customer's right to use the received bytes.

Commit the compact, sorted JSON object with exactly case, manifest, order, plan, use and verdict fields by SHA-256. The customer independently checks the order manifest and held-back outcome before signing. The contract checks authority over the commitment. It cannot attest to use, quality, administrative independence or the economics of real demand.
