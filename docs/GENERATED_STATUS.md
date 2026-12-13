# Generated release status

**This file is generated. Do not edit it by hand.**
Regenerate with `python3 scripts/generate_docs.py`.

## Release status

- Version: `2.19.2+53`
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
| SBOM SHA-256 | 8cd5958231bd796a0486d8b58844259853301675abf5a7a0d3cde3f6f09e66c5 |

## Test inventory

- Test files: **110**
- Test/testWidgets declarations: **731**
- Real-KDF files: **7**
- Inventory: `docs/testing/test-inventory.json`

A declaration count is not a pass count. Pass/fail evidence comes only from a committed evidence bundle for this exact commit.

## Recorded checks for this commit

| Check | Exit | Duration (s) | Required | Log SHA-256 |
|---|---|---|---|---|
| apk-build | 0 | 0 | yes | 3183d7b03025110e |
| apk-signature | 0 | 0 | yes | 92eba102a6e33665 |
| cold-signature | 0 | 0 | yes | 5575c271e9b604d3 |
| deb-build | 0 | 0 | yes | b8250fcb56134dd6 |
| deb-signature | 0 | 0 | yes | 6bae8cc48cbb52c3 |
| dependency-audit | 0 | 0 | yes | 531db7f60a49620c |
| formatting | 0 | 0 | yes | 46f8dc5fe4e11eeb |
| full-test-suite | 0 | 0 | yes | fbf603c58598a6b6 |
| install-smoke | 0 | 0 | yes | 8b6b32314bde9cab |
| license-inventory | 0 | 0 | yes | 97413597b9d7b15f |
| release-evidence | 0 | 0 | yes | 39ea721bed64ac5f |
| reproducibility | 0 | 0 | yes | af600544ca62d09c |
| sbom | 0 | 0 | yes | d093b0adaf796475 |
| secret-scan | 0 | 0 | yes | 7ff728a5877b4846 |
| security-mutation | 0 | 0 | yes | b52209039b72c76c |
| static-analysis | 0 | 0 | yes | 15faf485317feda5 |
| test-inventory | 0 | 0 | yes | d65bff2faea9aafb |

## Artifacts

| Artifact | SHA-256 | Signed | Signature verified |
|---|---|---|---|
| artifacts-2.19.2/x-wallet-2.19.2-amd64.deb | fedf2d71af2b70cc7d9b16d9413d4b1a8733d3bb7ab8d27a63513ff6c3f06ac1 | yes | yes |
| artifacts-2.19.2/x-wallet-2.19.2-android-arm64.apk | c06d2677c1afadecb94711a403a4214b23088b0f833158ac8e1ef4fc18dad673 | yes | yes |
| artifacts-2.19.2/x-wallet-2.19.2-android-universal.apk | df234c549036a6bca720468c9114817b4da4267dae496efb3e954c179cf7e751 | yes | yes |
| artifacts-2.19.2/x-wallet-2.19.2-docs.tar.gz | 67be68102faa52c6ebd264e0b1ab2af53201eaaa9c15e65cd247e998356066fc | no | NO |
| artifacts-2.19.2/SBOM.json | 8cd5958231bd796a0486d8b58844259853301675abf5a7a0d3cde3f6f09e66c5 | no | NO |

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
