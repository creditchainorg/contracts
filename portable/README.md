# Private synthetic order tests

Run `forge test --offline` here with Solidity 0.8.24. The standalone test harness does not need a live network. It covers consent binding, two competing successors, accounting, failed delivery of funds and the prospective governance path. Retain the original payee when retrying a rejected withdrawal.

Funding requires the buyer and four signatures bound to the one-use domain. The 1,000 synthetic micro-CCC principal is distinct from execution fees. A signature proves use of a key. Continued availability of its recovery material requires an independent preflight and cannot be inferred from a receipt. The beneficiary failure harness is a local EVM fixture.

This version is an isolated experiment. Do not deploy it on a public network or use real assets.
