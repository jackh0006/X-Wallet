# Internal security scorecard

This self-assessment covers candidate source `1d38f85`, the 1.6.1 documentation changes and the `1.6.2+20` signing-boundary and testnet-allowlist update. Scores are review judgments, not an independent audit or a measure of funds safety. Use testnet only. Larger holdings require a separately verified hardware signer and verification on its display.

| Category | Score | Evidence and remaining gaps |
|---|---:|---|
| Cryptography and key protection | 13/20 | Existing vault/KDF and tamper checks at `3d41030`; encrypted metadata and migration at `1326e1e`. Compromised-process access and zeroisation remain open. |
| Transaction security | 11/15 | Review and signing checks at `3d41030`; owning-vault pending migration at `1326e1e`. In 1.6.2 the signing services apply the session, signer address, compiled chain allowlist and stored spending policy themselves, and direct-entry tests prove refusal without any screen. The score is deliberately unchanged: token-unit and cumulative limits, policy-change review invalidation and physical-device signing remain open. |
| Testing and reliability | 12/15 | User-reported full suite on `1d38f85` passed 76 files. Mutation and parser checks in this update add targeted evidence, and 1.6.2 adds direct-entry boundary tests for the signing services and the chain allowlist. Coverage-guided fuzzing and soak tests remain open. |
| Supply chain and CI | 8/10 | Existing CI at `3d41030`; patched vendored SOCKS client at `1d38f85`. Third-party dependencies, CI signing and external audit remain open. |
| Release integrity | 0/10 | User-reported fixed-path reproducibility for `1d38f85`. The candidate has no verified signed packages or independent rebuild. |
| Recovery | 7/10 | Backup and rollback checks at `3d41030`; encrypted metadata migration at `1326e1e`. Physical erasure and power-loss recovery remain unproven. |
| Network privacy | 3/5 | SOCKS hostname-reply rejection at `1d38f85`; Tor and TLS controls at `3d41030`. Named-proxy bootstrap DNS and packet-capture validation remain open. |
| Compatibility | 2/5 | Historical Linux and Android builds at `3d41030`. Physical Android and cross-distribution tests remain open. |
| Accessibility | 3/5 | Existing transaction review and accessibility tests at `3d41030`. Real screen-reader and physical signing trials remain open. |
| Transparency | 4/5 | Privacy and evidence updates at `1326e1e` and `1d38f85`. Candidate release provenance remains open. |
| **Total** | **63/100** | No category was raised over the prior unreleased assessment. |

The candidate remains restricted to testnet only. No independent professional audit, physical cold-signing trial, independent rebuild, or host-wide DNS capture has been completed.

## Current local work

The unreleased price, native node and swap navigation changes are not independently audited
or release-verified. Provider response, route privacy and wallet behavior on
real networks still need end-to-end verification. No score is raised.

## 2.1.0 swap addendum

The swap feature adds a reviewed V2 router allowlist, exact-amount approvals,
on-chain simulation, a fixed minimum received and a separate
`SigningAuthority.requireDexOperation` gate. The internal score is deliberately
unchanged: no independent audit, no physical-device swap run, no live mainnet
swap evidence and no token-unit/cumulative spending limits were added. V2-only
routing is narrower than a production aggregator, and price impact can change
before inclusion. Treat the swap feature as small-amount, test-first software.
