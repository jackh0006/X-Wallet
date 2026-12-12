# Generated release status

**This file is generated. Do not edit it by hand.**
Regenerate with `python3 scripts/generate_docs.py`.

## Release status

- Version: `2.19.0+51`
- Exact source commit: recorded in `release/evidence.json` when a release bundle is published. It is deliberately not embedded here, because a document cannot contain the hash of the commit that contains it.
- Status: **VERIFIED FOR TESTING**

Status meanings: `VERIFIED` requires every source and release check; `PARTIALLY VERIFIED` means source checks passed but a release-only check is missing; `INCOMPLETE` means a required result is absent; `FAILED` means a recorded check or artifact failed.

## Source and toolchain

| Item | Value |
|---|---|
| Flutter | Flutter 3.47.6 • channel stable • https://github.com/flutter/flutter.git |
| Dart | Dart SDK version: 3.13.5 (stable) (Tue Sep 29 01:00:52 2026 -0700) on "linux_x64" |
| pubspec.lock SHA-256 | 80fe34e670f641c2e9c8a6b99c3feefdda7224a38f40a2f1277e361b93bef75c |
| verification/package-lock.json SHA-256 | c2d5d0a0f38bf460dda3e285eef240bd65fd888e750bcc7adb3c41d85f1ee9c0 |
| SBOM SHA-256 | 414c51d2f0a6c6bbc0697aa8aff2bef3bb64956252ba932854eaedb7bdfa6600 |

## Test inventory

- Test files: **108**
- Test/testWidgets declarations: **713**
- Real-KDF files: **7**
- Inventory: `docs/testing/test-inventory.json`

A declaration count is not a pass count. Pass/fail evidence comes only from a committed evidence bundle for this exact commit.

## Recorded checks for this commit

| Check | Exit | Duration (s) | Required | Log SHA-256 |
|---|---|---|---|---|
| android-inventory | 0 | 7.592 | yes | 11fe89d6239b674a |
| apk-build | 0 | 2176.361 | yes | 56df7628e6a904f8 |
| apk-signature | 0 | 5.871 | yes | 8f31c9ec3dc59fdb |
| branding | 0 | 11.495 | yes | 132fc95caa1935f0 |
| cold-signature | 0 | 10.948 | yes | 5575c271e9b604d3 |
| deb-build | 0 | 194.086 | yes | 44adff76b74f8942 |
| deb-signature | 0 | 0.254 | yes | 3ffa03d230e5846f |
| dependency-audit | 0 | 18.38 | yes | 531db7f60a49620c |
| formatting | 0 | 7.642 | yes | c9dc4850276fd4f1 |
| free-product | 0 | 8.487 | yes | 50b94ae3fc773193 |
| full-test-suite | 0 | 1650.136 | yes | 4bc115013706df07 |
| install-smoke | 0 | 1631.107 | yes | 4df7e0ad51e11246 |
| license-inventory | 0 | 0.272 | yes | 97413597b9d7b15f |
| release-evidence | 0 | 0.074 | yes | 0584d1ae1e3eae4f |
| release-signing-tests | 0 | 2.334 | yes | f391cd66c221fefb |
| reproducibility | 0 | 346.612 | yes | 95caff763ca96798 |
| sbom | 0 | 0.152 | yes | d093b0adaf796475 |
| secret-scan | 0 | 11.965 | yes | 7ff728a5877b4846 |
| security-mutation | 0 | 525.212 | yes | dc595e5123e2239d |
| static-analysis | 0 | 26.343 | yes | 6a074e7ab9302156 |
| test-inventory | 0 | 0.142 | yes | 1c8af78b96d21e83 |
| token-sources | 0 | 40.745 | yes | ace937f0635a36e3 |

## Artifacts

| Artifact | SHA-256 | Signed | Signature verified |
|---|---|---|---|
| artifacts-2.19.0/x-wallet-2.19.0-amd64.deb | a374a2d244736f470e21819b8ed65c6f22846d7902eb0ada42ce94c047d08624 | yes | yes |
| artifacts-2.19.0/x-wallet-2.19.0-android-arm64.apk | 1af9458c8148886ea04462080a2deb30cef4c027c1cfaf92c8a828449eb819d2 | yes | yes |
| artifacts-2.19.0/x-wallet-2.19.0-android-universal.apk | d52eff67b7f5d2e2650bf34f87aaacfd0f80ea54f2dc7cb8c6be3d7cdd8bec61 | yes | yes |
| artifacts-2.19.0/x-wallet-2.19.0-docs.tar.gz | 84ab413b960b5dbb38e724764109bd42a6de9962c889768e5feb8ba8a36fa9d3 | no | NO |
| artifacts-2.19.0/SBOM.json | 414c51d2f0a6c6bbc0697aa8aff2bef3bb64956252ba932854eaedb7bdfa6600 | no | NO |

## Android signing incident

- Incident status: `CLOSED — RELEASE SIGNER ROTATED AND DENYLISTED`
- Rotation verified: **yes**
- Denylisted certificates: 1

An Android artifact is never releasable while rotation is unverified or the denylist is empty. See [the incident record](security/INCIDENT_2026-11-KEYSTORE.md).

## Platform compatibility

| Platform | Arch | Package | Build | Install | Functional | Status |
|---|---|---|---|---|---|---|
| Ubuntu 24.04 | x86_64 | .deb / source | PASS | PASS (package smoke, 1.5.3) | NOT TESTED (interactive) | BUILD + PACKAGE ONLY |
| Debian 12 | x86_64 | .deb / source | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED |
| Fedora 40 | x86_64 | source | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED |
| Linux | arm64 | source | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED |
| Windows | x86_64 | source | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED |
| macOS | arm64/x86_64 | source | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED |
| Android | arm64-v8a | .apk | PASS | NOT TESTED | NOT TESTED | BUILD + SIGNATURE ONLY |

## Performance

Measured on: architecture=x86_64, cpuCount=2, dart=3.13.5, flutter=3.47.6 stable, kernel=7.0.0-42-generic, memoryGiB=3.8, os=Ubuntu 24.04.5 LTS

| Benchmark | Value | Unit | Status | Evidence |
|---|---|---|---|---|
| Argon2id 64 MiB, t=3, p=4 (native reference library) | 0.344 | s | MEASURED | tool/argon2_probe.dart, 2026-11-06 |
| Argon2id 64 MiB, t=3, p=4 (debug pure-Dart fallback) | 110 | s | MEASURED | test/vault_test.dart timing before native wiring, 2026-11-06 |
| Application startup to first frame | — | s | NOT TESTED | needs an X/Wayland session and a packaged build |
| Resident memory while idle | — | MiB | NOT TESTED | needs an X/Wayland session and a packaged build |
| Wallet derivation (BIP-39 to first address) | — | ms | NOT TESTED | planned |

## Honest limitations

- This project is self-assessed. It has **not** been independently audited.
- No automated test, signature, or score can guarantee the safety of funds.
- A compromised operating system, malware, or a stolen unlocked session can defeat a local hot wallet.
- Android releases are blocked until the historical signing key is rotated and denylisted.
- Full limitations: [docs/KNOWN_LIMITATIONS.md](docs/KNOWN_LIMITATIONS.md)

## Evidence files

- Manifest: `release/manifest.json`
- Checks: `release/checks.json`
- Artifacts: `release/artifacts.json`
- Test inventory: `docs/testing/test-inventory.json`
- SBOM: `docs/SBOM.json`
