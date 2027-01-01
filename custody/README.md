# Isolated custody research

These contracts are single-order experiments on a disposable private DevStation. All balances are valueless. Each micro-CCC is 10^12 test wei. They have no production role. Test locally with a pinned solc 0.8.24 and Foundry.

~~~sh
forge fmt --check src/Governance.sol test/Governance.t.sol test/Continuity.t.sol
forge test --offline
~~~

The original Continuity.sol retains its authenticated registration bytes. Full-directory formatting proposes wrapping and braces for that file. Apply such changes only as a new reviewed revision.

Continuity handles the generation-7 transfer race and the deadline alternative. The buyer deposits 1,000, vests 120 for the reviewer and 180 for the engineer. Either valid relayer can trigger an earned payment, always to its original address. A successor can take responsibility after the reviewer withdrawal when exactly 880 remains and the engineer is still unpaid. Two seats, the buyer and the incoming operator sign the same prior checkpoint. Only the first valid activation wins. A stale request, duplicate payout or retired completion emits a refusal with no principal movement. Gas is still charged. The remaining 700 goes to the named fulfiller on a buyer-accepted result or to the customer on deadline exit. If the engineer has already collected, this restrictive activation profile stops and preserves the deadline remedy.

Governance exercises a different order. The candidate slot must be empty at deployment. An unlisted applicant signs a planning-only admission with buyer and seat approvals. Publication of the 32-unit rule reserves an independently funded seven-unit prior fee. Tick 8 review needs the affected parties. Enactment at tick 9 needs fresh approvals and at least four actual blocks from publication. The newly admitted operator's term ends then. A new decision and new buyer consent govern generation 9. The departing payee can collect the authorized fee independently of rotation, once. Existing principal is never used for fees. Nine previously spent and eleven reserved are synthetic policy inputs used to compute the original remaining capacity. The new mandate records an authorization ceiling only. No payment can be made from it. Buyer exit cancels this authority and preserves all individual claims.

The contracts enforce narrow state, signatures, named recipients and windows. The supplied checkpoint is an attested reference. Independent verification must connect it to actual prior finality, verify delivery against the engineering files and check any claims about administration. The programs cannot establish physical quality, locate a missing private record or prove independent operation. A single fixture sponsor and one laboratory operator control this test environment.
