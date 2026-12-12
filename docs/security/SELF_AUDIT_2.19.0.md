# X Wallet 2.19.0 — internal self-audit

**Scope:** Linux amd64 package and Android ARM APKs built from source commit
`9009e93adc49d09e9078ff9af93f32306e8efcfd` (version `2.19.0+51`).

This is an **internal self-audit**, not an independent third-party audit. It
records what was actually executed for this release and what remains untested.
It is not a guarantee, certification, or approval for large amounts.

## What changed in this release

- Pattern app lock with a device-bound, Argon2id-protected cold-start wrapper.
- Vault session persistence across wallet/tab/background transitions; a
  hot/cold/online mode change drops the cached vault account keys.
- Cold-mode Home is explicitly offline with a confirmed hot-wallet switch.
- One-time testnet/USD-off migration, encrypted price cache, short-timeout
  provider fallback and Home repaint on price arrival.
- Exact-input/exact-output swaps, live per-venue comparison, bounded maximum
  approvals and USD network-fee estimates.
- Receipt hash/status/confirmations plus BscScan/Etherscan and Blockchair links.
- On-device Android ZXing QR scan in Send; decoding is local.
- Explicit public HTTP RPC opt-in with a cleartext warning; WebSocket RPC is
  not enabled.
- EIP-681 token-transfer QRs use the `address` recipient and the named token
  contract; non-payment contract calls are rejected.

## Defects found by this audit and fixed before the build

1. The RPC URL policy blocked IPv4 link-local but not IPv6 link-local,
   IPv4-mapped metadata, Alibaba/Azure metadata or the AWS IPv6 metadata
   address. A public-HTTP opt-in could therefore have reached a metadata
   service. Fixed in `lib/models.dart` with tests in `test/node_manager_test.dart`.
2. An EIP-681 token transfer (`ethereum:0xTOKEN@56/transfer?address=…`) was
   parsed as a payment to the token contract, prefilling a dangerous recipient.
   Fixed in `lib/qr_payload.dart`; the Send screen now selects the token and
   warns when the token is not in the wallet. Tests are in
   `test/qr_payload_test.dart`.

Both fixes are part of the tested commit `9009e93`.

## Verification performed

| Check | Result |
|---|---|
| `dart format --output=none --set-exit-if-changed lib test tool` | PASS |
| `flutter analyze --no-pub` | PASS — no issues |
| Full Flutter suite, 105 files / 713 declarations | PASS — 105 files, 0 failed, 0 skipped at `9009e93` |
| `scripts/security_mutation_check.py` | PASS |
| `scripts/secret-scan.sh` | PASS |
| `scripts/dependency-audit.py` | PASS |
| `scripts/license-check.py` | PASS |
| `scripts/sbom.py --out docs/SBOM.json` | PASS |
| `scripts/test_inventory.py --check` | PASS — 108 files / 713 declarations |
| `scripts/check_release_evidence.py` | PASS |
| Independent ethers.js cold-signature oracle | PASS |
| Linux `.deb` build | PASS — `a374a2d244736f470e21819b8ed65c6f22846d7902eb0ada42ce94c047d08624` |
| `.deb` OpenPGP signature | PASS — `CC819EF5E109A1518E840379D8C0CEC84BCCE06B` |
| Clean-container install/upgrade/launch | PASS — signed 2.18.5 → 2.19.0, Xvfb 20 s |
| Reproducibility, fixed path, two clean builds | PASS — `e9c1c74ace152c925c12b5637ee65c8df789fcd9e073670604d796b2a9cce4d1` |
| Android arm64 APK | PASS — `1af9458c8148886ea04462080a2deb30cef4c027c1cfaf92c8a828449eb819d2` |
| Android universal APK | PASS — `d52eff67b7f5d2e2650bf34f87aaacfd0f80ea54f2dc7cb8c6be3d7cdd8bec61` |
| Android signer certificate | PASS — `2A96A384EB0DB55BB4FB0FB2107DF386EEC595B38BC46225EF9B18309D93BA9A` |
| APK OpenPGP signatures | PASS |
| Release identity validator | PASS |
| Release gate | PASS — `VERIFIED` for the recorded checks |

The full suite is a fresh run: every one of the 105 non-integration files was
executed at `9009e93`; no baseline pass was reused. Real-Anvil integration
tests remain in the separate integration workflow.

## Key and secret boundary

- Wallet seeds and private keys are created and used only in the local app
  process. They are never sent through the RPC, price, explorer or QR paths.
- The vault uses Argon2id (64 MiB, t=3, p=4) + XChaCha20-Poly1305 with
  password and device-bound wrappers. Activity logs, receipts and metadata are
  encrypted at rest.
- The release signing key and Android keystore are owner-controlled and outside
  the repository. The OpenPGP secret-key files are passphrase-protected; the
  passphrase file and keystore target are mode `0600`, in a mode `0700`
  directory.
- Passphrases were supplied through owner-only files and environment variables;
  they were not printed, placed in an argument list, committed, or found in
  the APK build log (the build checks this explicitly).
- The QR scanner only receives a local MethodChannel result; it has no cloud
  decode path.
- `secret-scan`, `data_boundary_test`, `signing_boundary_test`,
  `clipboard_guard_test`, `log_canary_test` and `archive_preservation_test`
  are part of the recorded test set.
- The public signing record is `docs/security/RELEASE_SIGNING_2.19.0.md`.

What this does **not** prove: a compromised OS, a rooted phone, a same-UID
attacker while the app is unlocked, memory erasure in a managed runtime, or the
absence of unknown defects. A copied Android keystore plus its password can
sign a forged APK; users who care must verify the certificate fingerprint. The
source is AGPL-3.0-or-later and public, so copying or forking cannot be
prevented; signatures prove provenance, not exclusivity.

## Verification commands

The release evidence is `release/evidence.json`, bound to the source commit.
The source checks are recorded in `release/checks.json`; the published bundle
is checked by `.github/workflows/release-verify.yml` using
`scripts/verify-release-assets.sh` and `scripts/release-gate.py
--require-verified`.

Required source checks: formatting/static analysis, full Flutter suite, secret
scan, dependency advisory audit, licence inventory, CycloneDX SBOM, test
inventory, release evidence, and the independent ethers.js cold-signature
oracle. Required release checks: signed `.deb`, detached signature
verification, clean-rootfs install/launch, and fixed-path reproducibility.

Reproduction:

```bash
git checkout 9009e93adc49d09e9078ff9af93f32306e8efcfd
flutter pub get
flutter analyze --no-pub
bash scripts/test-suite.sh
scripts/reproducibility-check.sh 9009e93adc49d09e9078ff9af93f32306e8efcfd
```

## Known limitations

- No independent security audit.
- No physical Android device runtime/camera test in this environment.
- No live large-value transaction or Tor packet capture.
- A 3×3 pattern has less entropy than a long password; it is convenience, not
  hardware-backed key isolation.
- Public cleartext HTTP RPC is vulnerable to a network-path attacker. Literal
  link-local and documented metadata addresses are blocked; DNS rebinding is
  not proven blocked.
- WebSocket JSON-RPC is not implemented.
- The Android key is a password-protected JKS file, not an HSM.
- The release is not a substitute for an external audit, hardware wallet or
  air-gapped signing process for large funds.
