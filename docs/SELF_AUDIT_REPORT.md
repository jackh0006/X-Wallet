# Internal audit of the unreleased wallet

The assessment uses code review, file-backed tests, hostile-input tests, local Anvil transactions and an ethers.js signature fixture. The user reported a full suite run on commit 1d38f85 with 76 files passed and zero failed, skipped or timed out. The fixed-path reproducibility check reported identical manifests and SHA-256 8286fb2fc4ca8a200e0072b3604223e7d993ec0cfd2a816b7cb568633e7266ff. This is a user-provided terminal transcript, not an independently retained log. The documented findings and their individual status are in the [finding register](security/SELF_AUDIT_2026-11-28.md); the `1.6.2+20` signing-boundary and chain-allowlist change is recorded in [the 2026-11-30 record](security/SELF_AUDIT_2026-11-30.md). Commands, timestamps, exit codes and log hashes are in the [source evidence](../release/source-evidence.json).

| Category | Internal points | Basis and deductions |
|---|---:|---|
| Key handling | 13/20 | Vault authentication, KDF and rollback tests pass. Key material remains accessible in a compromised running process. |
| Transaction security | 11/15 | Session checks, exact signing fixture, decoded token calls and uncertain-broadcast recovery. In 1.6.2 the services themselves apply the session, signer address, chain allowlist and stored spending policy, with direct-entry refusal tests. The score is unchanged: token-unit and cumulative limits and physical signing remain open. |
| Testing | 12/15 | 76 files passed on 1d38f85 according to the user transcript; earlier Anvil evidence belongs to the earlier source. Two new targeted mutations were killed and bounded malformed-input checks passed; parser coverage and mutation coverage remain incomplete. |
| Supply chain | 8/10 | Source evidence, CycloneDX inventory, advisory checks, CI and CodeQL. Third-party libraries remain dependencies. |
| Release integrity | 0/10 | The candidate lacks verified signed packages and an independent rebuild. |
| Recovery | 7/10 | Backup, rollback and archive preservation tests. Shared archives and power-loss recovery remain open. |
| Network privacy | 3/5 | Cold gate, Tor, SOCKS and TLS pin tests. Device packet captures and proxy bootstrap privacy remain open. |
| Compatibility | 2/5 | Linux and Android CI builds. Physical Android compatibility remains unverified. |
| Accessibility | 3/5 | Scrollable review, full addresses and hold-to-confirm tests. Screen-reader and two-device trials remain open. |
| Transparency | 4/5 | Public findings and source verification records. Candidate artifact provenance remains open. |

**Internal evidence score: 63/100.** This measures coverage under the stated rubric. It gives no probability of avoiding loss. Use testnet only for this candidate. Use a separately verified hardware signer for larger holdings and verify the recipient, chain and amount on its own display.

The metadata vault migration is in `1326e1e` and SOCKS hostname-reply rejection in `1d38f85`. See [current scorecard](SECURITY_SCORECARD.md) and [test evidence](TEST_EVIDENCE.md). These changes have not received an independent security audit.
