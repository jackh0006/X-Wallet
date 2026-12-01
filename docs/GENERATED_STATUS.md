# Generated release status

**This file is generated. Do not edit it by hand.**
Regenerate with `python3 scripts/generate_docs.py`.

## Release status

- Version: `1.6.2+20`
- Exact source commit: recorded in `release/evidence.json` when a release bundle is published. It is deliberately not embedded here, because a document cannot contain the hash of the commit that contains it.
- Status: **VERIFIED FOR TESTING**

Status meanings: `VERIFIED` requires every source and release check; `PARTIALLY VERIFIED` means source checks passed but a release-only check is missing; `INCOMPLETE` means a required result is absent; `FAILED` means a recorded check or artifact failed.

## Source and toolchain

| Item | Value |
|---|---|
| Flutter | Flutter 3.47.6 • channel stable • https://github.com/flutter/flutter.git |
| Dart | Dart SDK version: 3.13.5 (stable) (Tue Sep 29 01:00:52 2026 -0700) on "linux_x64" |
| pubspec.lock SHA-256 | 396db5b244cf998baa31c931a0909d2a7ab5d0f4a2fe984e05523e9cfdb98232 |
| verification/package-lock.json SHA-256 | ad659384d423e91d21aab1d3f7b32d73eb78f6019effa9f6c6b638031363e5e7 |
| SBOM SHA-256 | f5aa484123fc5dfb4b050bbbe12be378cbe56495a2733d3cd9ff64201f4da2a9 |

## Test inventory

- Test files: **79**
- Test/testWidgets declarations: **480**
- Real-KDF files: **7**
- Inventory: `docs/testing/test-inventory.json`

A declaration count is not a pass count. Pass/fail evidence comes only from a committed evidence bundle for this exact commit.

## Recorded checks for this commit

| Check | Exit | Duration (s) | Required | Log SHA-256 |
|---|---|---|---|---|
| static-analysis | 0 | 4.834 | yes | b0bda16800606de4 |
| full-test-suite | 0 | 912.888 | yes | e091fddb01c17961 |
| secret-scan | 0 | 4.304 | yes | 7ff728a5877b4846 |
| cold-signature | 0 | 6.771 | yes | 5575c271e9b604d3 |
| dependency-audit | 0 | 6.026 | yes | 531db7f60a49620c |
| sbom | 0 | 0.138 | yes | 2eae3b70d7706078 |
| test-inventory | 0 | 0.233 | yes | 7e1285c45d9a0a33 |
| release-evidence | 0 | 0.058 | yes | 3994d518c6a20854 |
| license-inventory | 0 | 0.604 | yes | ab9b22cbedaa80d3 |
| deb-build | 0 | 35.275 | yes | 4f36eace08ced79d |
| reproducibility | 0 | 257.63 | yes | bd6acee4a659d17b |
| mutation-targeted | 0 | 93.522 | yes | 568e2fbae231f519 |
| anvil-integration | 0 | 38.904 | yes | 1d7130e5c760ea3d |
| install-smoke | 0 | 330.422 | yes | a8f39b60e9019af5 |
| install-upgrade | 0 | 327.255 | yes | 9fafa74a7f4f0a0d |
| deb-signature | 0 | 0.133 | yes | b3f0fc34c4053b48 |
| android-signer | 0 | 5.437 | yes | ec23f660826c2df6 |

## Artifacts

| Artifact | SHA-256 | Signed | Signature verified |
|---|---|---|---|
|  | 650483f08b037c9a5e4a9fcd16ad4e16fb29d8ede732e6676ced66b1a022a710 | yes | yes |
|  | f5aa484123fc5dfb4b050bbbe12be378cbe56495a2733d3cd9ff64201f4da2a9 | no | NO |
|  | f74474477380abe71b6a6a8c43f96c4262d2a34b076fb800d3b76d73db97c92e | yes | yes |
|  | a763f3020eaeac366f4e5ff3cfe85f9dffdd256e3403204b3480fbdf195e15c2 | yes | yes |
|  | 5d3bdebc155395815150ea538665783f015ae87a4a5170613ad596f70c53a977 | no | NO |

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

## Open gate problems

- No independent professional audit.
- No physical Android device, screen-reader session or two-device signing trial.
- Token-unit and cumulative spending limits are not enforced.
- Findings F1 (vault key hierarchy) and F4 (network isolation) remain open.
