# Generated release status

**This file is generated. Do not edit it by hand.**
Regenerate with `python3 scripts/generate_docs.py`.

## Release status

- Version: `2.19.1+52`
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
| SBOM SHA-256 | 5af809961f29efcfd3c1eb7428427281c7b3dd5638a1afe18c6b09175f6b8203 |

## Test inventory

- Test files: **108**
- Test/testWidgets declarations: **723**
- Real-KDF files: **7**
- Inventory: `docs/testing/test-inventory.json`

A declaration count is not a pass count. Pass/fail evidence comes only from a committed evidence bundle for this exact commit.

## Recorded checks for this commit

| Check | Exit | Duration (s) | Required | Log SHA-256 |
|---|---|---|---|---|
| android-inventory | 0 | 4.439 | yes | b8c2d5764e3f42f7 |
| apk-build | 0 | 1876.705 | yes | 296de5d904c5af24 |
| apk-signature | 0 | 6.215 | yes | 6c14424b9f38dbb6 |
| branding | 0 | 3.99 | yes | 132fc95caa1935f0 |
| cold-signature | 0 | 6.573 | yes | 5575c271e9b604d3 |
| deb-build | 0 | 0 | yes | 8b1a2f476ec41717 |
| deb-signature | 0 | 0.645 | yes | dbf0137131a6bcb5 |
| dependency-audit | 0 | 4.508 | yes | 531db7f60a49620c |
| formatting | 0 | 4.627 | yes | dc3824352f8e1515 |
| free-product | 0 | 3.549 | yes | 50b94ae3fc773193 |
| full-test-suite | 0 | 0 | yes | 2fca43eb7421ef5b |
| install-smoke | 0 | 852.852 | yes | 962b2695e5fe2af0 |
| license-inventory | 0 | 0.17 | yes | 97413597b9d7b15f |
| release-evidence | 0 | 0.057 | yes | a8a0163f5d9eeaa6 |
| release-signing-tests | 0 | 1.287 | yes | 53a7d6da7242fd3b |
| reproducibility | 0 | 355.902 | yes | 113080abde9e63a4 |
| sbom | 0 | 0.103 | yes | d093b0adaf796475 |
| secret-scan | 0 | 7.205 | yes | 7ff728a5877b4846 |
| security-mutation | 0 | 217.072 | yes | dc595e5123e2239d |
| static-analysis | 0 | 32.594 | yes | f5017d726b0c7ec1 |
| test-inventory | 0 | 0.129 | yes | f103dc89c8d3f6ad |
| token-sources | 0 | 12.236 | yes | ace937f0635a36e3 |

## Artifacts

| Artifact | SHA-256 | Signed | Signature verified |
|---|---|---|---|
| artifacts-2.19.1/x-wallet-2.19.1-amd64.deb | 99cc1c89777543dcc3454e5a98203493b7dc6db8f6a3d6ef9ef58eae7240f0d3 | yes | yes |
| artifacts-2.19.1/x-wallet-2.19.1-android-arm64.apk | 22787f16ea26f34885b09f625888a32a8df486cdfeda83b294fd747a03bb1d4c | yes | yes |
| artifacts-2.19.1/x-wallet-2.19.1-android-universal.apk | 7e2f5054aa62278f0c1f4e5dcfb647d1cb051e5fb3ab01d07eea5566d0c14d99 | yes | yes |
| artifacts-2.19.1/x-wallet-2.19.1-docs.tar.gz | c6d4a4c3b25c4128681d7bc137220550e2006f53e451b86519a7834f552ac2b3 | no | NO |
| artifacts-2.19.1/SBOM.json | 5af809961f29efcfd3c1eb7428427281c7b3dd5638a1afe18c6b09175f6b8203 | no | NO |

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
