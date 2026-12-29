# Enterprise commitments · v1

Import inspectCharter, verifyDecision, canonical and digest from the enterprise subpath. These are Node-side readers for bounded laboratory agreements. No signing, transaction submission, secret storage or production deployment.

An enterprise ID is a lowercase SHA-256 commitment to the initial identity map and customer scope. The charter commits, in full, to the version, role keys, permitted capability class, admissions, limits, voting rule, spending and termination terms. charter_digest is the digest of the object before inserting that field. The v1 compatibility profile supports release assessments and reconciliation. An unsupported version, repeated public ID, combined signer role, invalid threshold, extra field or changed digest is rejected. Use sorted ASCII object keys, safe integer values, UTF-8 and compact JSON. Array order is significant. Exclude duplicate object keys when decoding external data.

Decision signatures are Ed25519 signatures over the canonical array containing the domain string creditchain.enterprise/1 and the complete decision. Include org, epoch, sequence, previous digest, actors, kind, timestamp and exact operation data. The signed record digest covers both decision and signatures. The pinned current charter, decision-specific permission set, registered public keys, wallet policy and previous log head must come from independent trusted state. verifyDecision checks the supplied signers, scope syntax and epoch. It does not discover the applicable quorum or prove a signature is current by itself.

The authenticated service layer must check business terms and approval history. Off-chain signatures do not replace payment finality. Use the separate service or session contracts to verify claims, balances, refunds and withdrawals.

For a complete journal, supply the sixth argument with org, seq, prev and notBefore from the previous trusted state. Set prev to the initial charter digest for the first approval. Advance the sequence and earliest timestamp monotonically. Change the expected epoch only after replay validates the succession quorum.
