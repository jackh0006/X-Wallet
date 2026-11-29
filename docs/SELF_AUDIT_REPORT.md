# Internal audit of the unreleased wallet

The assessment uses code review, file-backed tests, hostile-input tests, local Anvil transactions and an ethers.js signature fixture. The recorded full suite covered wallet source e9b9349. Subsequent transport edits require fresh release evidence. The documented findings and their individual status are in the [finding register](security/SELF_AUDIT_2026-11-28.md). Commands, timestamps, exit codes and log hashes are in the [source evidence](../release/source-evidence.json).

| Category | Internal points | Basis and deductions |
|---|---:|---|
| Key handling | 13/20 | Vault authentication, KDF and rollback tests pass. Key material remains accessible in a compromised running process. |
| Transaction security | 11/15 | Session checks, exact signing fixture, decoded token calls and uncertain-broadcast recovery. Physical signing and direct UI races remain open. |
| Testing | 12/15 | 74 files passed on the recorded source and three Anvil cases passed. Parser coverage and mutation coverage are incomplete. |
| Supply chain | 8/10 | Source evidence, CycloneDX inventory, advisory checks, CI and CodeQL. Third-party libraries remain dependencies. |
| Release integrity | 0/10 | The candidate lacks verified signed packages and an independent rebuild. |
| Recovery | 7/10 | Backup, rollback and archive preservation tests. Shared archives and power-loss recovery remain open. |
| Network privacy | 3/5 | Cold gate, Tor, SOCKS and TLS pin tests. Device packet captures and proxy bootstrap privacy remain open. |
| Compatibility | 2/5 | Linux and Android CI builds. Physical Android compatibility remains unverified. |
| Accessibility | 3/5 | Scrollable review, full addresses and hold-to-confirm tests. Screen-reader and two-device trials remain open. |
| Transparency | 4/5 | Public findings and source verification records. Candidate artifact provenance remains open. |

**Internal evidence score: 63/100.** This measures coverage under the stated rubric. It gives no probability of avoiding loss. Use testnet or disposable test funds for this candidate. Use a separately verified hardware signer for larger holdings and verify the recipient, chain and amount on its own display.
