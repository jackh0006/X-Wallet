# Internal security scorecard

This self-assessment covers candidate source `1d38f85` and the subsequent test and documentation changes. Scores are review judgments, not an independent audit or a measure of funds safety. Use testnet only. Larger holdings require a separately verified hardware signer and verification on its display.

| Category | Score | Evidence and remaining gaps |
|---|---:|---|
| Cryptography and key protection | 13/20 | Existing vault/KDF and tamper checks at `3d41030`; encrypted metadata and migration at `1326e1e`. Compromised-process access and zeroisation remain open. |
| Transaction security | 11/15 | Review and signing checks at `3d41030`; owning-vault pending migration at `1326e1e`. The cold-signing UI checks spending policy, while the underlying service trusts caller-supplied authorization and does not independently apply the policy. This remains an open finding; physical-device review remains open. |
| Testing and reliability | 12/15 | User-reported full suite on `1d38f85` passed 76 files. Mutation and parser checks in this update add targeted evidence. Coverage-guided fuzzing and soak tests remain open. |
| Supply chain and CI | 8/10 | Existing CI at `3d41030`; patched vendored SOCKS client at `1d38f85`. Third-party dependencies, CI signing and external audit remain open. |
| Release integrity | 0/10 | User-reported fixed-path reproducibility for `1d38f85`. The candidate has no verified signed packages or independent rebuild. |
| Recovery | 7/10 | Backup and rollback checks at `3d41030`; encrypted metadata migration at `1326e1e`. Physical erasure and power-loss recovery remain unproven. |
| Network privacy | 3/5 | SOCKS hostname-reply rejection at `1d38f85`; Tor and TLS controls at `3d41030`. Named-proxy bootstrap DNS and packet-capture validation remain open. |
| Compatibility | 2/5 | Historical Linux and Android builds at `3d41030`. Physical Android and cross-distribution tests remain open. |
| Accessibility | 3/5 | Existing transaction review and accessibility tests at `3d41030`. Real screen-reader and physical signing trials remain open. |
| Transparency | 4/5 | Privacy and evidence updates at `1326e1e` and `1d38f85`. Candidate release provenance remains open. |
| **Total** | **63/100** | No category was raised over the prior unreleased assessment. |

The candidate remains restricted to testnet only. No independent professional audit, physical cold-signing trial, independent rebuild, or host-wide DNS capture has been completed.
