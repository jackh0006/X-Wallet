# X Wallet — review bundle

Source code base: `048fb28`. Documentation in this bundle includes later updates. For tracked source and exact commit history see the repository.
This snapshot collects the documents listed in `scripts/build_review_bundle.py`.

---

## `README.md`

<div align="center">
  <img src="assets/icon/x-wallet-256.png" alt="X Wallet" width="128" />
  <h1>X Wallet</h1>
  <p><strong>Your keys. Your device. Your EVM wallet.</strong></p>
  <p>A free, open-source, self-custodial wallet for Android and Linux.</p>

  [![Latest release](https://img.shields.io/github/v/release/jackh0006/X-Wallet?label=release&sort=semver)](https://github.com/jackh0006/X-Wallet/releases/latest)
  [![Verify CI](https://github.com/jackh0006/X-Wallet/actions/workflows/verify.yml/badge.svg?branch=main)](https://github.com/jackh0006/X-Wallet/actions/workflows/verify.yml)
  [![CodeQL](https://github.com/jackh0006/X-Wallet/actions/workflows/codeql.yml/badge.svg?branch=main)](https://github.com/jackh0006/X-Wallet/actions/workflows/codeql.yml)
  [![License: AGPL-3.0-or-later](https://img.shields.io/badge/license-AGPL--3.0--or--later-blue)](LICENSE)
  [![Platform](https://img.shields.io/badge/platform-Linux%20amd64%20%7C%20Android-lightgrey)](https://github.com/jackh0006/X-Wallet/releases/latest)
  [![OpenSSF Scorecard](https://img.shields.io/ossf-scorecard/github.com/jackh0006/X-Wallet?label=OpenSSF%20Scorecard)](https://securityscorecards.dev/viewer/?uri=github.com/jackh0006/X-Wallet)
</div>

<!-- BEGIN GENERATED:status -->
> **X Wallet 1.6.1+19** · 77 test files · 463 test declarations
>
> [Download the latest release](https://github.com/jackh0006/X-Wallet/releases/latest) · [Full test evidence](docs/TEST_EVIDENCE.md) · [Release status](docs/GENERATED_STATUS.md)
<!-- END GENERATED:status -->

> **Candidate status:** X Wallet 1.6.1+19 is a **self-audited, testnet-only pre-release**. Use it only with testnet assets and newly created test keys. Do not import recovery phrases protecting real funds or send real assets. The application supports mainnet networks, so select a testnet explicitly. This policy is guidance and is not enforced by the app.
>
> The assessment is internal and does not establish readiness for real funds. See the [self-audit report](docs/SELF_AUDIT_REPORT.md) and [candidate release notes](docs/releases/1.6.1.md).
>
> **AI reviewers:** start with [AI_REVIEW_PACKET.md](AI_REVIEW_PACKET.md).
> It is self-contained and uses raw links, so the GitHub code browser and its
> rate limits are not required. A one-file bundle is
> [docs/REVIEW_BUNDLE.md](docs/REVIEW_BUNDLE.md).

![X Wallet on Linux](docs/screenshots/linux-home-1.5.0.png)


## Contents

- [Why X Wallet](#why-x-wallet)
- [Supported networks](#supported-networks)
- [Download, verify, install](#download-verify-install)
- [Quick start](#quick-start)
- [Feature tour](#feature-tour)
- [Security and encryption](#security-and-encryption)
- [Proof: test evidence](#proof-test-evidence)
- [X Wallet advantages](#x-wallet-advantages)
- [Known limitations](#known-limitations)
- [Risk and responsible use](#risk-and-responsible-use)
- [Documentation](#documentation)
- [Contributing and security](#contributing-and-security)
- [License](#license)

## Why X Wallet

X Wallet is built for people who want a real self-custodial wallet on their
phone and on their desktop, without an account or a cloud.

- **Self-custodial by design.** The recovery phrase and signing keys stay on
  your device. There is no account, no custody, and no sign-up.
- **Android and Linux.** A signed Android APK with a native KDF and a real
  `.deb` with a desktop launcher, upgrade path, and user-data preservation.
- **Cold signing built in.** Create an offline signer and an online companion
  from the same open-source application; private-key-only wallets can pair and
  sign too.
- **Multiple wallets in one vault.** Add, switch, rename, and remove wallets
  with one vault password.
- **Any vault password, honestly scored.** Short and long passphrases are
  accepted; a live strength meter shows Very weak through Very strong.
- **USDT and USDC by default.** BNB, USDT, and USDC appear in every BSC wallet
  with contracts read from the chain.
- **Verified public RPC doors.** Default nodes include BNB Chain, PublicNode,
  1RPC, Blast, and 48.club public endpoints.
- **Privacy is a setting, not an afterthought.** Tor, SOCKS5, HTTPS proxies,
  custom RPC nodes, TLS pinning, and fail-closed routing.
- **Review before you sign.** Full recipient, chain, nonce, fee, maximum-cost,
  and calldata checks, with hold-to-confirm.
- **Encrypted local history.** Vault, activity log, and receipts are protected
  at rest with Argon2id and XChaCha20-Poly1305.
- **Free and open source.** AGPL-3.0-or-later, no subscription, no paywall, no
  ads, and no analytics SDK in the locked dependency inventory.
- **Verification evidence.** Tests, targeted mutation checks, CodeQL, an SBOM,
  fixed-path reproducibility checks, and an ethers.js cross-check are documented
  with their scope in the test evidence.
- **Ethereum and BNB.** One EVM engine, explicit chain IDs, independent nodes, explorers and token lists.
- **Ethereum tokens.** USDT, USDC and XAUT (Tether Gold) are shipped with canonical contracts.
- **Price choice.** Pick CoinMarketCap, CoinGecko, Binance or automatic; the wallet never silently switches.
- **Android hardening.** Native Argon2id, background/idle vault lock, 6-digit
  PIN rules, optional wipe-after-failures, FLAG_SECURE, obscured-touch
  rejection, R8/obfuscation, and a verified signer gate.

## Supported networks

Version **1.6.0** supports **BNB Smart Chain** mainnet (56) / testnet (97) and
**Ethereum** mainnet (1) / Sepolia (11155111). Each chain has its own nodes,
explorer key and token list. Additional
EVM networks are planned; support begins only when a release documents it.

## Download, verify, install

Get the latest release from:

**<https://github.com/jackh0006/X-Wallet/releases/latest>**

```bash
# 1. Download the package and checksums from the release page.
# 2. Verify the download.
sha256sum x-wallet-1.6.0-amd64.deb
sha256sum -c SHA256SUMS
gpg --import x-wallet-signing-key.asc
gpg --fingerprint CC819EF5E109A1518E840379D8C0CEC84BCCE06B
gpg --verify SHA256SUMS.asc SHA256SUMS

# 3. Install.
sudo apt install ./x-wallet-1.6.0-amd64.deb
```

The Debian package is `x-wallet`. It replaces `bnb-wallet`, preserves the
existing user-data directory, and keeps `/usr/bin/bnb-wallet` as a
compatibility alias.

The release is signed with owner key
`CC819EF5E109A1518E840379D8C0CEC84BCCE06B`. Verify the fingerprint through an
independent channel before trusting it.

### Android

Download the APK that matches the phone:

- `x-wallet-1.6.0-android-arm64.apk` — almost every modern Android phone,
  including the Huawei Y9 2019.
- `x-wallet-1.6.0-android-universal.apk` — ARM 32-bit and 64-bit phones if you
  are not sure about the CPU. It no longer carries the x86_64 emulator slice,
  so it is smaller than the 1.5.1 universal build.

**Android releases since 1.5.3 use the same signing identity**
(`2a96a384eb0db55bb4fb0fb2107df386ecc595b38bc46225ef9b18309d93ba9a`).
Android will not install it as an in-place upgrade over a 1.5.1 build signed
by `db12869c…9748d3`. Export a portable backup first, then uninstall the old
app and install 1.6.0. Uninstalling removes app data; the backup is the
recovery path.

The Android app uses the same logo, label, vault, tokens, spending controls,
English-only UI, and cold-signing protocol as Linux. It ships the native
Argon2id library, clears signing keys when it leaves the foreground, rejects
overlay touches, and blocks screenshots. Install it with the Android file
manager. Android asks you to allow installs from the file manager once.

Tor on Android uses **Orbot**; open [the Android guide](docs/ANDROID.md) for the
short setup steps. Android uses the system file picker for backups and cold
payloads, so the app never needs broad storage permission.

## Quick start

1. Install X Wallet and open it from your application menu.
2. Create a new wallet using test keys reserved for this candidate.
3. Write the recovery phrase on paper and verify the backup.
4. Check the derived address against an independent record.
5. Select a testnet explicitly, then use only testnet assets for transactions.
6. Choose a custom RPC node or enable Tor/SOCKS routing if you want more
   control over network privacy.

## Feature tour

### Encrypted local vault

The vault uses Argon2id (64 MiB, t=3, p=4) and XChaCha20-Poly1305 with a
two AEAD wrappers around a random data key: the password wrapper opens the payload, and the device wrapper adds at-rest defense in depth. The device wrapper is not a required second factor.
Writes are atomic, permissions are hardened, and the v1 vault format migrates
on save.

### Transaction review that shows the details

Before signing, X Wallet shows the full checksummed recipient, chain, nonce,
fee fields, maximum cost, and token calldata. Hold-to-confirm prevents a
single accidental tap. Address-poisoning checks and an uncertain-broadcast
state are part of the flow.

### Cold and offline signing

Cold mode blocks every app-initiated network call (RPC, prices, explorer history and node probes). The binary still links networking code; OS-level isolation is documented in the cold-wallet guide. The online companion prepares the
request and broadcasts the signed result. Pairing, expiry, replay protection,
and field allowlists are enforced, and a separate ethers.js implementation
reconstructs and verifies the signed bytes.

### Privacy routing

Choose direct HTTPS, HTTP/HTTPS proxy, SOCKS5, or Tor. Standard certificate and
hostname validation always runs before any SPKI pin. Privacy mode fails closed;
it does not silently fall back to a direct connection.

### Local history and receipts

Activity records and receipt images are stored in encrypted local envelopes.
Lock, PIN backoff, idle lock, and erase-all-data controls are built in.

## Security and encryption

| Control | Implementation |
|---|---|
| Vault key derivation | Argon2id, 64 MiB, t=3, p=4 |
| Vault encryption | XChaCha20-Poly1305, two AEAD wrappers, authenticated header |
| Device binding | Device secret in the platform secure store, separate from the vault file |
| Storage | Atomic writes, restrictive permissions, no-follow checks, process lock |
| Transaction integrity | Local signing with chain, nonce, recipient, value, fee, and calldata checks |
| Cold signing | Offline signer has no network; companion prepares and broadcasts signed bytes |
| Transport | TLS validation first, SPKI pins second, Tor/SOCKS/proxy, fail-closed routing |
| Release integrity | Signed `SHA256SUMS`, SHA-256, CycloneDX SBOM, reproducible fixed-path build |

Read [Cryptography](docs/CRYPTO.md), [Threat model](docs/THREAT_MODEL.md), and
the [AI and human review guide](docs/AI_REVIEW.md) for the full design and
evidence map.

## Proof: test evidence

Every mark below is from already-recorded local evidence or a green GitHub
Actions run. No new tests were invented for this page.

### Code quality and policy

| Mark | Test | Command / evidence | What it proves |
|---|---|---|---|
| ✅ PASS | Formatting | `dart format --output=none --set-exit-if-changed lib test tool` | Source is consistently formatted and easier to review. |
| ✅ PASS | Static analysis | `flutter analyze --no-pub` | No analyzer issues in the wallet code. |
| ✅ PASS | Default test suite | `bash scripts/test-suite-fast.sh` — 68/68 non-integration files, 0 failed | Unit, widget, vault, network, and security tests pass. |
| ✅ PASS | Test inventory | `python3 scripts/test_inventory.py --check` — 73 files / 415 declarations | Every test file is accounted for; none is silently missing. |
| ⚠️ NOT RE-RUN | Mutation testing | Last recorded 1.5.3 run: 5/5 killed, 97 s | Not re-run for the 1.6.0 tree; do not treat the old result as 1.6.0 evidence. |
| ✅ PASS | Branding validator | `python3 scripts/check_branding.py` | User-facing product identity is consistent. |
| ✅ PASS | Free-use validator | `python3 scripts/check_free_product.py` | No subscription, paywall, ads, or payment SDK. |

### Cryptography, vault, and signing

| Mark | Test | Command / evidence | What it proves |
|---|---|---|---|
| ✅ PASS | Production KDF | `test/kdf_production_test.dart` — native Argon2id 64 MiB, t=3, p=4 | Real key derivation works and the pure-Dart path agrees. |
| ✅ PASS | Independent cold signature | `verification/` ethers.js oracle — 8 substitutions rejected | A separate ethers.js implementation verifies one published fixture and rejects eight field substitutions. It is a cross-check, not a live differential test of the Dart codec. |
| ✅ PASS | Cold wallet protocol/service | `cold_wallet_protocol_test`, `cold_wallet_service_test` | Pairing, expiry, replay, substitution, persistence, and broadcast rules are enforced. |
| ✅ PASS | Backup/restore E2E | `test/backup_restore_e2e_test.dart` — 4/4 | Create, backup, wipe, restore, wrong password, tamper, and truncation cases pass. |
| ✅ PASS | Release signing tools | `bash scripts/test_release_signing.sh` — 6 cases | Valid signatures pass; wrong key, tampered package/sums, missing signature, and unknown key are rejected. |
| ✅ PASS | Android signer inventory | `bash scripts/test_android_inventory.sh` | Signer fingerprints are read correctly and passwords do not leak into output. |

### Chain, transactions, and privacy

| Mark | Test | Command / evidence | What it proves |
|---|---|---|---|
| ✅ PASS | Real EVM integration | Anvil 1.9.0, chain 97 — 3/3 | Native transfer, wrong-chain rejection, and ERC-20 deploy/mint/transfer/approve/revoke/revert work against a real EVM node. |
| ✅ PASS | RPC adversarial tests | `test/rpc_adversarial_test.dart` | Wrong chain, malformed JSON/HTML, oversized balances, and unsafe URLs are rejected. |
| ✅ PASS | TLS pinning | `test/tls_pinning_test.dart` | Standard certificate validation runs first; a pin cannot bypass CA/hostname checks. |
| ✅ PASS | Privacy routing | Tor/proxy/privacy test files | Traffic follows the configured route; no silent fallback. |
| ✅ PASS | Transaction review | `send_intent_test`, `tx_lifecycle_test`, `hold_to_confirm_test` | Recipient, chain, nonce, fees, calldata, maximum cost, and hold-to-confirm are checked before signing. |

### Release, build, and supply chain

| Mark | Test | Command / evidence | What it proves |
|---|---|---|---|
| ✅ PASS | Linux release build | `flutter build linux --release` | The desktop release bundle builds successfully. |
| ✅ PASS | Debian package build | `bash scripts/build-deb.sh` | A real `x-wallet-1.6.0-amd64.deb` is produced. |
| ✅ PASS | Package sanity | `dpkg-deb -x` + `ldd` + secret-name scan | Native libraries resolve and no secret-bearing filenames are packaged. |
| ✅ PASS | Install / launch / upgrade / uninstall | `scripts/package-smoke.sh` on Ubuntu 24.04 | Install, launch, upgrade from `bnb-wallet` 1.0.9 with data preserved, uninstall, and reinstall all work. |
| ✅ PASS | Fixed-path reproducibility | `bash scripts/reproducibility-check.sh` — archive `440aff80…` | Two builds at the same fixed path produce the identical archive and manifest. |
| ⚠️ NOT TESTED | Cross-runner reproducibility | Fixed-path same-host run only | No independent runner rebuild for 1.6.0. |
| ✅ PASS | Secret scan | `bash scripts/secret-scan.sh` | No secrets in the current tree. |
| ✅ PASS | Dependency advisory audit | `python3 scripts/dependency-audit.py` | No current advisory flags for the locked dependencies. |
| ✅ PASS | License inventory | `python3 scripts/license-check.py` | Every dependency license is inventoried. |
| ✅ PASS | SBOM | `python3 scripts/sbom.py` — 116 packages | The full dependency inventory is published and hashed. |
| ✅ PASS | Release evidence identity | `python3 scripts/check_release_identity.py` | Manifest, SBOM, evidence, and artifact hashes bind to one source commit. |
| ✅ PASS | Release identity negative tests | `python3 scripts/test_release_identity.py` | Stale, tampered, malformed, and ambiguous identities are rejected. |
| ✅ PASS | Localization | `test/localization_test.dart` | English is the only supported language; translations are not shipped. |
| ✅ PASS | Spending safety | `test/spending_policy_test.dart` — 5/5 | Freeze signing, allowlist, and native per-transaction limit are enforced before signing. |
| ✅ PASS | Data boundary | `test/data_boundary_test.dart` — 4/4 | No telemetry/AI SDK; no network in key modules; a single HTTP choke point. |
| ✅ PASS | Hosted CI | `main`: `verify`, `docs-sync`, `integration`, `package-smoke`, `CodeQL` | Every required workflow is green. |
| ✅ PASS | CodeQL | C/C++, JavaScript/TypeScript, Python, Actions | Static security analysis runs across four languages. |
| ✅ PASS | Generated-docs sync | `python3 scripts/generate_docs.py --check` | Generated status and README blocks match the committed files. |

The full command-by-command record is in
**[docs/TEST_EVIDENCE.md](docs/TEST_EVIDENCE.md)** and
**[docs/TEST_RESULTS.md](docs/TEST_RESULTS.md)**.

## X Wallet advantages

X Wallet is designed for a different starting point: a native Linux desktop,
local key custody, and a built-in cold-signing workflow.

### What you get with X Wallet

| Advantage | Why it matters |
|---|---|
| **Native Linux `.deb` and Android APK** | The same wallet, logo, colors, English-only UI, vault, tokens, and cold protocol on desktop and phone. |
| **Built-in cold/offline signing** | The offline signer and online companion live in one open-source codebase. |
| **Tor / SOCKS5 / proxy routing** | Privacy is a first-class setting, with fail-closed routing. |
| **Two-wrapper local vault** | Argon2id plus XChaCha20-Poly1305; the password opens the payload and the device secret adds at-rest defense in depth. |
| **Exact transaction review** | Full recipient, chain, nonce, fee, maximum-cost, and calldata checks before signing. |
| **Encrypted local history** | Activity logs and receipts are protected at rest. |
| **No account, no KYC, no ads** | No sign-up, no subscription, no paywall, and no analytics SDK in the locked dependency inventory. |
| **Open source and reproducible** | AGPL-3.0-or-later, SBOM, checksums, and a fixed-path reproducible build. |
| **Data-preserving package migration** | Upgrading from the previous package keeps existing wallet data and compatibility aliases. |
| **415 test declarations** | Evidence is published: unit, widget, security, mutation, integration, and release tests. |

### Compared by wallet style

This is a design comparison, not a safety ranking. “Varies” means the feature
depends on the specific product or configuration.

| Capability | X Wallet | Browser-extension wallets | Mobile wallets | Hardware wallets |
|---|---|---|---|---|
| Native Linux desktop package | **Built in** | Browser-bound | Phone-first | Companion app |
| Local encrypted vault | **Built in** | Varies | Varies | On device |
| Built-in cold/offline signing | **Built in** | Varies | Varies | Requires hardware |
| Tor / SOCKS5 routing | **Built in** | Varies | Varies | Varies |
| Hold-to-confirm review | **Built in** | Varies | Varies | Varies |
| Open-source code | **AGPL-3.0** | Varies | Varies | Varies |
| Reproducible fixed-path build | **Yes** | Varies | Varies | Varies |
| No account required | **Yes** | Varies | Varies | Yes |

## Known limitations

- This is a self-audit. An independent professional audit and physical Android,
  screen-reader and two-device cold-signing trials remain outstanding.
- Reproducible builds have been checked at a fixed path on one machine.
  Independent rebuilds and final candidate release artifacts remain outstanding.
- A named SOCKS proxy can require local bootstrap DNS. RPC services can see
  requests, and ISPs and proxy operators can observe network metadata.
  User-selected DNS over HTTPS is unsupported.
- Metadata migration verifies the encrypted copy before deleting legacy
  preference keys. Old filesystem blocks, snapshots, backups and legacy
  directories may retain earlier plaintext.
- The cold signing UI checks the spending policy. The underlying signing service
  relies on caller-supplied authorization and does not independently apply that
  policy. Parser and mutation coverage remain incomplete.

[Privacy model](docs/PRIVACY_MODEL.md) · [Self-audit report](docs/SELF_AUDIT_REPORT.md)

## Risk and responsible use

X Wallet is a self-custodial software wallet. You control the keys, so you also
control the security boundary.

- **Device security.** A compromised operating system, malware, or an attacker
  with the same user account can read an unlocked session.
- **Recovery phrase.** Write it on paper and store it offline. There is no
  recovery service.
- **RPC trust.** A node operator can see your addresses and requests. Use your
  own node or the privacy routing options for more control.
- **Candidate funds policy.** Use testnet assets only. Keep real funds and their
  recovery phrases outside this pre-release. For real holdings, use a separately
  verified hardware signer and verify transaction details on its own display.
- **Network fees.** Blockchain fees are paid to the network, not to X Wallet.
- **Download integrity.** Download only from the official release page, verify
  the published SHA-256, and verify `SHA256SUMS.asc` against the signing
  fingerprint obtained independently.

## Documentation

| Guide | What it covers |
|---|---|
| [Project completion](docs/PROJECT_COMPLETION.md) | What X Wallet is, install, recovery, and support status |
| [AI and human review guide](docs/AI_REVIEW.md) | Repository map, verification commands, and 0–100 rubric |
| [Security scorecard](docs/SECURITY_SCORECARD.md) | Internal self-assessment, evidence, and OpenSSF Scorecard |
| [Test evidence](docs/TEST_EVIDENCE.md) | Every command and result in one place |
| [Test results](docs/TEST_RESULTS.md) | Recorded test runs and environment |
| [Security](SECURITY.md) | Security policy and reporting |
| [Threat model](docs/THREAT_MODEL.md) | Assets, adversaries, and controls |
| [Crypto](docs/CRYPTO.md) | KDF, vault envelopes, and key handling |
| [Backup and recovery](docs/BACKUP_AND_RECOVERY.md) | Recovery phrase and vault recovery |
| [Cold wallet](docs/COLD_WALLET.md) | Offline signer and companion workflow |
| [Network guide](docs/network/NETWORK_GUIDE.md) | RPC, Tor, proxies, and privacy |
| [Privacy setup](docs/PRIVACY_SETUP.md) | VPN/VLESS before Tor, Tor chaining, proxy commands, and logs |
| [Rename compatibility](docs/RENAME_COMPATIBILITY.md) | Preserved identifiers and package migration |
| [Risk controls](docs/RISK_CONTROLS.md) | Spending controls and operational guidance |
| [Data control and AI boundary](docs/DATA_CONTROL.md) | What stays local and what leaves the device |
| [Historical runtime-access assessment](docs/NO_RUNTIME_ACCESS.md) | Internal checks and limits on claims about AI and builder access |
| [High-value custody](docs/HIGH_VALUE_CUSTODY.md) | Custody tiers and operating guidance |
| [Release evidence](docs/RELEASE_EVIDENCE.md) | How releases are built and verified |
| [Update playbook](docs/UPDATE_PLAYBOOK.md) | Change-scoped verification and the fast release path |
| [Verified defaults](docs/DEFAULTS.md) | Default tokens, public RPC doors, and the checks behind them |
| [Android guide](docs/ANDROID.md) | Install, Orbot, backup, biometrics, and cold signing on Android |

## Contributing and security

Contributions are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) and
[CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md) before opening a pull request.

Report security issues privately to **jackh109867@gmail.com**. Never send a
seed phrase, private key, password, or live wallet file.

## License

X Wallet is free software under the **GNU Affero General Public License v3.0 or
later**. See [LICENSE](LICENSE).

X Wallet is free to use: no subscription, paid license, paywall, advertisement,
or payment is required for core wallet functions. Blockchain network fees are
paid to the network, not to X Wallet. Donations are optional and separate.

---

## `SECURITY.md`

# Security policy

X Wallet is AI-assisted and self-assessed personal-use software wallet. Do
not report a security issue in a public GitHub issue and do not include seed
phrases, private keys, vault files, passwords, or live transaction data in a
report. AI assistance and self-assessment are not independent review.

## Reporting a vulnerability

Email jackh109867@gmail.com with:

- a concise description and affected version/commit;
- safe reproduction steps using only throwaway keys and a local/test network;
- impact and any suggested mitigation.

The maintainer will acknowledge reports privately, assess impact, prepare a
fix, and coordinate disclosure with the reporter. Target first response:
within 7 days; fix or mitigation plan for a confirmed high issue: within 30
days. There is no bounty program, and this project does not claim a funded
bounty or a long public track record.

### PGP

Release and report key fingerprint:

```
CC819EF5E109A1518E840379D8C0CEC84BCCE06B
```

Public key: `docs/keys/x-wallet-signing-key.asc`. Verify the fingerprint
through an independent channel before trusting it. Encrypt sensitive report
details to this key if you can.

### Safe harbour

Good-faith research on your own test keys, a local node, and testnet is
welcome. Do not test against other people's wallets, mainnet funds, or
third-party infrastructure without permission.

## Security status

Automated checks, source review, and package signatures reduce risk; no
software wallet can prove safety for every environment. Read
[SECURITY_AUDIT.md](SECURITY_AUDIT.md),
[docs/THREAT_MODEL.md](docs/THREAT_MODEL.md), and
[docs/KNOWN_LIMITATIONS.md](docs/KNOWN_LIMITATIONS.md) before use. The
version-specific pass/fail record and confirmation rule are in
[docs/RELEASE_EVIDENCE.md](docs/RELEASE_EVIDENCE.md).

This project has **no independent third-party security audit**. The
self-assessment, automated tests, SBOM, and release gate are evidence of
engineering work, not an audit opinion.

## Supported versions

| Version | Status |
|---|---|
| `1.5.3` | Current release; signed Linux package and Android APKs; owner key `CC819EF5E109A1518E840379D8C0CEC84BCCE06B` |
| `1.5.1` | Previous release; Android APKs used the older `db12869c…9748d3` signer |
| `1.2.0` | Previous stable release; superseded by 1.3.0 |
| `1.0.10` and earlier | Historical; use their release notes and do not treat old results as evidence for a new build |
| Any APK signed by the historical `10c13aa9…25b85` key | **Blocked and denylisted** |

## Key rotation

If a signing key, seed phrase, device, or release account is suspected
compromised, stop distributing the affected artifact. Create a replacement
identity outside the repository, publish its fingerprint through a trusted
out-of-band channel, and issue a signed release note. The historical Android
release key is compromised; it must never be reused. The full timeline,
impact, owner actions, and current `UNVERIFIED` rotation status are in
[docs/security/INCIDENT_2026-11-KEYSTORE.md](docs/security/INCIDENT_2026-11-KEYSTORE.md).

---

## `SECURITY_LIMITATIONS.md`

# Security Limitations

This file is the correct place for material scope and risk. Advertising pages
should link here instead of hiding these facts.

- **No independent audit.** The project publishes an internal self-audit, not a
  third-party audit or certification.
- **Android runtime not tested here.** The APK build, ABI, permissions, and
  signatures are verified, but no physical phone was connected during this
  audit. Use the Huawei Y9 2019 checklist.
- **Cold wallet is a demonstration/prototype.** Physical air-gap, two-device,
  and hardware-isolation security are NOT TESTED.
- **Candidate use.** Use this self-audited pre-release with testnet assets and
  newly created test keys only. Keep real funds and their keys out of it.
- **Compromised OS.** Malware, a rooted phone, or a same-UID attacker can read
  an unlocked session.
- **Managed memory.** Dart/Android cannot guarantee secure erasure; `mlockall`
  is Linux-only and best-effort.
- **RPC trust.** Balances, nonces, fees, and history come from the chosen node;
  a lying provider can mislead the review screen but cannot forge a local
  signature.
- **Fixed-path reproducibility.** Different absolute build paths may differ
  because Flutter embeds paths.
- **No physical hardware-wallet support** is claimed in 1.x.

---

## `docs/THREAT_MODEL.md`

# Threat Model — X Wallet

For the unreleased update, see the [internal audit and verification scope](SELF_AUDIT_REPORT.md) and [privacy model](PRIVACY_MODEL.md).

Created by jackh0006 (jackh109867@gmail.com)

This page states plainly what the wallet protects against, what it does not,
and where it fails. Nothing here should be read as "unhackable" or "military
grade". Software carries risk; this document describes ours.

**Current release:** 1.6.0+18 (tag `v1.6.0`). Internal self-assessment 70/100;
release gate RELEASE APPROVED for the recorded checks; **not independently
audited and not approved for large amounts**. The exact claim status is in
[`CLAIM_REGISTER.md`](CLAIM_REGISTER.md).

## Assets

| Asset | Where it lives | How it is protected |
|---|---|---|
| 24-word seed phrase | In memory only after unlock; in the vault file under Argon2id + XChaCha20-Poly1305, with a second device wrapper | The password wrapper opens the payload; the device wrapper is defense-in-depth, not a required second factor. See docs/CRYPTO.md |
| Private keys | In memory after unlock; persisted only inside the vault | Same envelope as the seed |
| Vault password | Never stored | Only an Argon2id verifier-side KEK exists; there is no recovery path |
| Device-bound secret | Linux owner-only local drawer | Never in preferences or the vault file; Linux is not hardware-bound |
| App-lock PIN | Only as a salted Argon2id hash in secure storage | Exponential backoff on failures: 1 s, 2 s, 4 s … capped at 15 min |
| BscScan API key | Secure storage | Public-but-private value; erased with "Erase all data" |
| Transaction history | Local receipts and pending sends are persisted encrypted; explorer history is fetched live | Receipts use `BNBRCPT1`; pending rows may contain signed transaction bytes |
| Cold pairing (public addresses + fingerprint) | Encrypted device metadata | Fingerprint must be compared out-of-band |
| Cold unsigned request / signed response | Encrypted device metadata | Bounded to 20 each; no seed or key |
| Device configuration (network, RPC nodes, Tor host/port, auto-lock) | Encrypted device metadata | Legacy preference copies can remain in snapshots and backups |

## What this wallet defends against

1. **Stolen vault file.** A copy of `bnb-wallet-vault.bnb` needs the
   password. The device secret adds defense in depth on the same machine,
   but it is not a required second factor. Moving the file
   to another machine, or exfiltrating it via malware, yields nothing.
2. **Weak passwords / offline brute force.** Any password guess costs an
   Argon2id run (64 MiB, t=3, p=4) per attempt, per salt. There are no
   shortcuts in the file: parameters live in an authenticated header.
3. **Tampering / KDF abuse.** The entire header (magic, version, KDF
   parameters, salt) is authenticated data for every AEAD box. The parser
   also accepts only the published fixed Argon2id profile before it derives a
   key, so a hostile backup cannot request unbounded KDF memory or CPU.
4. **Malicious contacts / address poisoning.** The send dialog shows the
   full grouped, checksummed address and warns when a recipient shares a
   4+ character prefix or suffix with an address already on the device —
   the classic "drip address" scam.
5. **Contract-recipient mistakes.** Before confirmation, the app reads the
   recipient's on-chain code and warns when it is a contract.
6. **Shoulder surfing & screen capture.** Linux desktops have no reliable
   application-level equivalent to protected screenshots; this is a
   documented gap, see below.
7. **Idle exposure.** Auto-lock (configurable; 60 s default) and an
   immediate lock on backgrounding clear keys from memory.
8. **PIN guessing across restarts.** The backoff window is persisted in
   secure storage, so killing the app does not reset the counter.
9. **Keyboard side channels for seeds.** Seeds are entered by tapping
   official BIP-39 words through a picker; the IME/keyboard never receives
   the phrase, so gesture-typing traces and auto-learn dictionaries stay
   clean.
10. **Network observers (when Tor mode is on).** All RPC and explorer
   traffic is routed through a local SOCKS5 connector (Tor). DNS travels
   inside the tunnel. If the proxy is down, calls fail — the app never
   silently falls back to a direct connection.
11. **Cold-wallet field substitution.** A signed response is accepted only
   if its raw EIP-1559 transaction matches the exact pending request field
   by field (chain, nonce, fees, gas limit, recipient, value, calldata),
   its hash matches the raw bytes, and its signature recovers to the paired
   address. A changed request cannot reuse an old signature.
12. **Cold-wallet replay.** A request id can be signed once; a response is
   accepted only while its request is pending; a transaction hash already
   broadcast is refused. The node's returned hash must equal the locally
   computed hash, otherwise the wallet reports an unknown outcome and does
   not resend automatically.
13. **TLS interception with a trusted-but-wrong certificate.** Optional
   SPKI pinning runs *after* standard CA and hostname validation. A pin can
   never make an untrusted or wrong-host certificate acceptable. Pinned
   HTTP CONNECT is refused rather than silently downgraded.

## Cold-wallet threats (implemented flow)

The cold flow separates the seed holder (offline) from the network holder
(public pairing only). Its security depends on the user comparing the pairing
fingerprint and reviewing the transaction on the cold screen.

| Threat | Control | Residual risk |
|---|---|---|
| Malicious pairing replaces the recipient addresses | Pairing is public data; the fingerprint binds the chain and every paired address and must be compared on both devices out-of-band | If the user skips the fingerprint comparison, a substituted pairing is accepted |
| Online companion prepares a dishonest request (wrong recipient/fee) | Cold device decodes and displays the exact request; the user must approve it | A user who does not review the cold screen can sign a dishonest request |
| Signed response substitutes fields | Full field-by-field comparison, request hash, raw parse, `r`/`s`/`yParity`, transaction hash, signer recovery | A bug in the shared codec could affect both sides; the independent ethers.js check is the cross-check |
| Replay of a signed response | Single-use request id, pending-request requirement, broadcast-hash burn list | Reinstalling the app clears local replay state; the chain nonce still prevents a second valid transaction with the same nonce |
| Unsigned request sits on disk too long | 30-minute default lifetime, 24-hour hard cap, expiry checked at sign and verify time | Clock skew beyond 5 minutes causes refusal, not acceptance |
| QR/file channel is observed | Envelopes contain only public tx data and public addresses | The channel is not confidential; it does not need to be |
| Cold device has no network but is compromised | Cold mode performs no app-initiated network calls; the binary still links network code; keys stay in process memory while unlocked | A compromised OS can read memory or the seed; out of scope |
| Online companion is compromised | It never holds a key, and it cannot forge a signature for the paired address | It can refuse service, lie about fees, or withhold a response |

The cold protocol is not a substitute for a hardware wallet: the seed exists
in the cold device's process memory while unlocked, and there is no secure
element or trusted display.

## What this wallet does NOT defend against

Honesty section. These are real limits, not corner cases.

- **A compromised device or OS.** Keyloggers, rootkits, screen readers, or
  a malicious keyboard on a rooted/android-modified device can defeat any
  local protection, including the secure store. Out of scope.
- **Malicious RPC endpoints or explorer API.** A lying endpoint can show
  fake balances or reflect the wrong history. The wallet does not verify
  chain data independently (light-client proofs are not implemented).
- **On-chain privacy.** Blockchains are public ledgers. Any address you
  transact with, and everyone running a node, can link amounts and
  counterparties. Tor hides *where you asked*, not *what the chain says*.
- **ISP/traffic analysis with Tor on.** Your ISP still sees that you are
  sending traffic to Tor (or to a bridge endpoint). It does not see the
  destinations inside the tunnel unless it also runs the guard.
- **Tor entry/exit observers.** A malicious guard with a malicious exit
  could correlate traffic patterns for non-TLS traffic; the wallet is
  HTTPS-only, so exits see ciphertext only.
- **Clipboard.** Addresses and amounts can be copied. Malware reading the
  clipboard can substitute addresses. Always compare the full grouped
  address in the confirmation dialog.
- **Linux FLAG_SECURE gap.** On desktop, screenshots are not blocked at
  the toolkit level. Lock your session when leaving the machine.
- **Flash shred guarantees.** "Erase all data" overwrites the vault with
  random bytes before deletion, but wear-leveling means copies can linger
  in flash. Deleting the device secret removes the app's device factor, but a
  retained vault copy plus the password remains decryptable. Crypto-erasure
  is not a guarantee here.
- **Seed loss.** There is no recovery. If you lose the seed phrase and
  forget the vault password, the funds are gone. The app cannot fix this.
- **User error.** Sending to the wrong (valid) address, losing the seed,
  or confirming a scam transaction is out of scope for any software.
- **Cold-flow user checks.** The cold device must display and the user must
  review the recipient, amount, fee cap and calldata. The software binds the
  bytes but cannot force a human to read the screen. The pairing fingerprint
  must be compared on both devices; skipping that check defeats the pairing
  control.
- **Cold-mode field testing.** The flow is covered by automated tests and a
  fake broadcast, not by a documented two-physical-device exercise.
- **Camera QR on Linux.** Not implemented; file and paste are the transports.
- **Historical credential exposure.** The old Android release keystore was
  committed publicly and remains compromised. It is not a Linux package
  credential and Android work is outside this assessment.
- **Memory locking is best-effort.** `prctl(PR_SET_DUMPABLE, 0)` and the core
  limit are asserted on Linux; `mlockall` can fail under a low memlock limit.
  Windows/macOS are not covered by the kernel-state test.
- **Independent verification — honest status.** The cryptography sits on
  published, reviewed primitives (Argon2id, XChaCha20-Poly1305, HKDF — from
  the pinned `cryptography` package; secp256k1 via `web3dart`; SOCKS5 from
  `socks5_proxy`). The EIP-1559 serialization is project code, because the
  available RLP helper encoded byte strings incorrectly; it is cross-checked
  against ethers.js 6.17.0 in `verification/verify.cjs`. What no software
  author alone can hand you is a **third-party security audit of this
  release** — if you plan to hold serious value here, require one before
  doing so, and ask for the latest audit statement:
  **jackh109867@gmail.com**. The current claim-by-claim status is
  [`CLAIM_REGISTER.md`](CLAIM_REGISTER.md) and
  [`HARDENING_REPORT.md`](HARDENING_REPORT.md); neither claims to be an
  external audit.

## Risk register (continuous self-assessment)

Reviewed on 2026-11-13 against `1.6.0+18` (tag `v1.6.0`, commit
`pending`). The exact identity is in `release/evidence.json`. This is an
internal assessment, not an independent audit.

| Risk | Attack scenario | Impact | Likelihood | Mitigations | Residual risk | Test evidence |
|---|---|---|---|---|---|---|
| Malware / compromised OS | Keylogger, memory reader, screen capture | Total loss | Medium | Auto-lock, dumpable=0, core limit, encrypted vault, no plaintext logs | A same-user attacker can read an unlocked process; no secure element | `memory_protection_test`, `encrypted_log_store_test`, `log_canary_test` |
| Malicious RPC provider | Fake balance, wrong chain, bogus fee/history | Wrong decision, loss | Medium | Chain-ID validation on connect and probe, HTTPS-only, optional Tor, local signing, review screen | No light-client proof; a lying node can still mislead | `nodes_test`, `node_manager_test`, `tls_pinning_test`, `privacy_config_test` |
| Malicious token contract | Non-standard `transfer`, hidden fee, fake metadata | Loss or misleading review | Medium | Exact 4+32+32 calldata, contract address shown, decimals bounded, simulation, fee-on-transfer log check | A contract can still behave unexpectedly on-chain | `send_intent_test`, `fuzz_and_property_test`, `tx_lifecycle_test` |
| Address poisoning | Lookalike prefix/suffix address in history/clipboard | Loss | Medium | Full checksummed address, grouped display, affix warning, clipboard guard | User can still confirm the wrong valid address | `wallet_core_test`, `clipboard_guard_test`, `send_intent_test` |
| Supply-chain compromise | Malicious dependency or GitHub Action | Total loss | Medium | Lockfiles, pinned action SHAs, SBOM, dependency advisory audit, license inventory, CodeQL, secret scan | No formal reproducibility proof yet; upstream compromise remains possible | `verify` workflow, `dependency-audit.py`, `sbom.py`, `license-check.py` |
| Historical Android signing key | Forged APK carrying the exposed `10c13a…25b85` identity | Distribution authenticity loss | **Confirmed exposure** | Removed from tree, history scan, denylisted, 1.5.3 and later use the certificate `2a96a384…3ba9a`; the 1.5.1 certificate `db12869c…9748d3` is distinct | Users who skip signature verification can still install a forged APK; 1.6.0 is not an in-place upgrade over 1.5.1 | `docs/security/INCIDENT_2026-11-KEYSTORE.md`, `scripts/verify-android-signer.sh` |
| Vault/backup theft | Copy vault file or backup | Loss if password weak | Low–Medium | Argon2id 64 MiB/t=3/p=4, double wrapper, device secret, fixed header policy | Weak password remains weak; device secret is a local drawer, not hardware | `vault_test`, `kdf_production_test`, `vault_import_rollback_kdf_test` |
| Clipboard substitution | Malware replaces copied address | Loss | Medium | Secret detection, auto-clear, full address review, affix warning | Clipboard is inherently untrusted | `clipboard_guard_test` |
| Phishing / social engineering | Fake support, fake site, seed request | Total loss | Medium | No dapp browser, no remote seed entry, plain-language warnings | User can still be tricked into revealing the seed | UI tests, documentation |
| Physical theft | Stolen unlocked machine | Total loss | Low | Auto-lock, password KDF, device secret | An unlocked session is exposed | `navigation_flow_test`, `vault_test` |
| Malicious update | Trojanised package | Total loss | Low | GPG-signed `.deb`, `SHA256SUMS`, release gate, provenance attestations | User must verify the signature/fingerprint independently | `release-check.sh`, `release-gate.py` |
| Memory inspection | Dump/core or debugger | Key disclosure | Medium | `PR_SET_DUMPABLE=0`, `RLIMIT_CORE=0`, best-effort `mlockall` | Dart GC memory cannot be securely erased; no claim is made | `memory_protection_test` |
| Offline-signing substitution | Modified request or response | Wrong signature | Low | Canonical RLP, field-by-field verify, checksum, expiry, replay list, independent ethers.js check | Shared codec bug could affect both sides; physical two-device test not done | `cold_tx_codec_test`, `cold_wallet_protocol_test`, `cold_wallet_service_test`, `verification/verify.cjs` |

A risk is never marked "closed" here without a test that names the exact
commit. The generated status report and the release gate are the current
evidence index.

## Android-specific threats

Android adds attack surfaces that a Linux desktop does not have. These are the
controls and the honest limits in 1.6.0.

| Threat | Control | Residual risk |
|---|---|---|
| Screen capture / recents thumbnail | `FLAG_SECURE` on every screen | A rooted/camera-equipped attacker can still photograph the screen |
| Tapjacking / overlay | `filterTouchesWhenObscured` on the Android view | A compromised OS or accessibility service can still inject events |
| Backup extraction | `allowBackup=false`, `dataExtractionRules` excludes root, no broad storage permission | A rooted device or vendor backup tool may bypass app-level flags |
| Clipboard substitution | Secret-shaped text is blocked; copied addresses clear after 30 s; full address review | Clipboard is inherently untrusted |
| Malicious keyboard / IME learning | Seed entry uses an in-app word picker; secret fields disable suggestions, autocorrect and personalized learning | The OS keyboard can still observe non-secret fields |
| Keystore/TEE compromise | Device secret is Keystore-wrapped; StrongBox/TEE where available | The current key is not yet user-auth-bound; a compromised OS can use it while the app runs |
| Rooted / emulator / debugger | No silent block; local warnings are planned | A rooted device can read app memory and bypass many controls |
| Malicious RPC / price / IP service | Fixed hosts, HTTPS, system CAs only, no wallet data in price requests; IP echo only on route test | Those services still see the request and the public IP |
| Fake APK | Approved signer gate, old certificate denylisted, signed checksums | Users who skip signature verification can install a fake build |
| Intent spoofing / deep links | Only the launcher activity is exported; no deep links | A malicious app can still show a fake UI and phish the user |
| Offline signing on Android | Cold mode sets the RPC offline; QR/file/paste protocol with field verification | No camera QR scanner in 1.6.0; no two-device physical test |
| Native KDF | Android ships `libargon2-arm.so`; 64 MiB/t=3/p=4 unchanged | Device timing and low-memory behavior are **NOT TESTED** on a physical phone |

## When Tor mode is useful, and when it is not

Useful: reducing which nodes see *your IP asking about your addresses* —
useful if your address is linked to a publicly known identity and you do
not want the RPC provider to correlate it.

Not useful: hiding activity from the chain, hiding identity already baked
into past transactions, or bypassing a malware/keyboard compromise.

## Responsible disclosure

Found an issue? Contact jackh0006 <jackh109867@gmail.com>. Please include
reproduction steps. Do not test against addresses you do not own.

Anything in this document you cannot reproduce or that sounds like trust
instead of proof? Email me — I will show you the runnable proof, or say
plainly that it can only be proven by use (docs/STANDARDS.md explains which
is which).

---

## `docs/CRYPTO.md`

# Cryptography Spec — X Wallet v1.0.5

Created by jackh0006 (jackh109867@gmail.com)

Implementation: `lib/vault.dart`, `lib/kdf.dart`, `lib/security.dart`,
`lib/storage.dart`, `lib/cold_tx_codec.dart`,
`lib/cold_wallet_protocol.dart`, `lib/net/privacy_client.dart`,
`lib/memory_protection.dart`.
Crypto primitives are provided by the `cryptography` package (XChaCha20-
Poly1305, HKDF-SHA256), the reference Argon2 implementation via
`dargon2_core`/`dargon2_flutter` (Argon2id), `web3dart`/`wallet` (secp256k1,
keccak256, EIP-55), and `socks5_proxy` for SOCKS5 transport.

One serialization component is project code: the canonical EIP-1559/RLP
codec in `lib/cold_tx_codec.dart`. The available `rlp` helper encoded every
`List<int>` as an RLP list, so addresses and calldata were serialized
incorrectly. The replacement is not a new cryptographic primitive; it is a
strict encoder/decoder cross-checked against ethers.js 6.17.0 in
`verification/verify.cjs`.

## Vault envelope v2 ("BNBVL004", version byte 2)

Stored at `<app-support>/bnb-wallet-vault.bnb`, base64 of the binary
envelope. Total binary layout, in order:

```
offset  size  field
0       8     magic   "BNBVL004" (0x42 0x4e 0x42 0x56 0x4c 0x30 0x30 0x34)
8       1     version 0x02
9       4     Argon2id memory KiB, uint32 LE   (65536)
13      4     Argon2id iterations, uint32 LE   (3)
17      4     Argon2id parallelism, uint32 LE  (4)
21      16    salt (random)
37      24    paperBox nonce
61      32    paperBox ciphertext  (DEK, 32 bytes)
93      16    paperBox MAC (Poly1305)
109     24    deviceBox nonce
133     32    deviceBox ciphertext  (same DEK)
165     16    deviceBox MAC
181     24    payloadBox nonce
205     N     payloadBox ciphertext (JSON vault)
205+N   16    payloadBox MAC
```

AAD for ALL THREE AEAD boxes is bytes [0..37) — the header including
parameters and salt. Consequences:

- Any modification of magic, version, KDF parameters or salt makes every
  box fail authentication. Parameter downgrade attacks are impossible
  without also holding the DEK (i.e. having broken the wrappers already).
- The payload integrity covers the header: cut-and-mix attacks across
  historical vaults fail because each vault has its own random salt.

Keys:

```
KEK_pw   = Argon2id(password, salt, 64 MiB, t=3, p=4, 32-byte tag)
KEK_dev  = HKDF-SHA256(ikm=deviceSecret, salt=0x00×32,
                       info="bnb-wallet/device-kek-v2", L=32)

Where deviceSecret lives: Android/iOS keep it in the platform keyring
(Android Keystore-backed), read at most once per session. Desktops (Linux,
macOS, Windows) deliberately keep it in an owner-only (0600) drawer file
beside the vault in the app's data directory — the Linux keyring plugin
performs libsecret calls synchronously inside the GTK window thread, which
froze weak machines mid-wallet-creation. Machine binding is defense-in-depth, not a required second factor: on Linux
the device secret is an owner-only file beside the vault, so an attacker who
copies the whole data directory and knows the password can open the vault.
The password wrapper alone is sufficient to recover the payload. Existing vaults
migrate once (keyring → drawer on the first vault operation after the
update); if a vault's keyring secret cannot be read, the wallet retries once
and FAILS CLOSED — it never mints a replacement that would orphan the vault.
DEK      = 32 random bytes (CSPRNG), never stored in the clear
paperBox = XChaCha20-Poly1305(KEK_pw,  DEK, AAD=header)
deviceBox= XChaCha20-Poly1305(KEK_dev, DEK, AAD=header)
payload  = XChaCha20-Poly1305(DEK, plaintext-JSON, AAD=header)
```

## Argon2id backend and measured cost

The production parameters are fixed at **64 MiB, t=3, p=4, 32-byte tag**
(RFC 9106 low-memory profile). The implementation is selected in
`lib/kdf.dart`:

1. The reference C Argon2 library bundled by `dargon2_flutter`
   (`libargon2.so` on Linux, `argon2.dll` on Windows, the macOS dylib), or
   the platform's `libargon2.so.1`.
2. The pure-Dart `cryptography` Argon2id only when no native library can be
   loaded. This is the same algorithm and parameters, but much slower.

Android 1.5.0 ships the same reference C library as `libargon2-arm.so`,
built from `android/app/src/main/cpp/` and loaded through the FFI path in
`lib/kdf.dart`. The 64 MiB / t=3 / p=4 parameters are identical to Linux. The
release APK contains that library; device-level timing is **NOT TESTED** in this
environment.

Measured on the release-check machine (Ubuntu 24.04, 2 physical cores,
3.8 GiB RAM, Flutter 3.47.6 / Dart 3.13.5): **344 ms** for one 64 MiB,
t=3, p=4 derivation through the native reference library. The same
derivation through the debug-mode pure-Dart fallback took roughly **110 s**,
which is why the native path is the production requirement and why the
fallback must never be silently accepted for a release.

Tests:

- `test/kdf_production_test.dart` asserts the fixed parameters, cross-checks
  the native output against the independent pure-Dart Argon2id at 1 MiB, and
  performs one real 64 MiB vault round-trip with a 60 s performance guard.
- Envelope/format suites use `VaultCipher.debugKdfOverride`, an
  assert-guarded test seam compiled out of release builds. It changes no
  production parameter and cannot be reached in a release binary.

A time-out, OOM, or native-library crash is recorded as `FAILED` or
`INCOMPLETE`; it is never treated as a passing KDF test.

Decryption opens both wrappers and compares the two recovered DEKs in
constant time; a mismatch ("both boxes authenticate but disagree") is a
tampering indicator and fails closed. The payload is then decrypted with the
password-derived DEK, so the password wrapper is sufficient on its own; the
device wrapper is an additional at-rest factor, not a required one. Any failure surfaces one generic
message — "Wrong password, device key unavailable, or corrupted vault" — so
there is no oracle that says which factor was wrong.

Device secret: 32 fresh CSPRNG bytes, base64 in the platform secure store
under key `device_secret_v2` (Android: Keystore-backed
flutter_secure_storage; Linux: libsecret). It is created on first vault
write and destroyed by "Erase all data". If the secure store is unreadable,
vault operations fail closed with DeviceKeyException rather than weaken.

## Legacy read-only path (v1, "BNBVL003", version byte 1)

v1.0.2 envelopes are single-box: header(AAD) ‖ nonce ‖ ct ‖ mac, keyed by
Argon2id(password, salt) directly. v1.0.3 accepts them with the same
parameter floor and upgrades nothing silently: the next vault save re-wraps
the data in v2. The version byte must be 1 for the v1 path.

## App-lock PIN

- Record format: `a2:<saltB64(16 bytes)>:<hashB64(32 bytes)>` in secure
  storage key `app_lock_pin_hash`.
- `hash = base64(Argon2id(pin, nonce=ascii(saltString), 64 MiB, t=3, p=4))`
  — the base64 salt string itself (22 bytes) is the Argon2 salt, so the
  record is deterministic for a given PIN+salt.
- Comparison is constant-time over the raw bytes.
- Records without the `a2:` prefix (v1.0.2 SHA-256) are refused and
  deleted; the lock screen then takes the user to a fresh setup.
- Failed-unlock backoff: after the n-th failure, the next attempt waits
  `min(2^(n-1), 900)` seconds. State is `"<count>:<untilEpochMs>"` in
  secure-storage key `app_lock_backoff`; reading the remaining window
  re-anchors it to "now + remaining", so booting backward/forward does
  not reset it. Vault password attempts are already rate-limited by
  Argon2id's cost.

## Cold-wallet transaction format (EIP-1559)

Implemented in `lib/cold_tx_codec.dart`; used by the cold signer, the strict
response verifier and the online broadcast gate.

Unsigned payload:

```
0x02 || rlp([
  chainId, nonce, maxPriorityFeePerGas, maxFeePerGas,
  gasLimit, to, value, data, accessList
])
```

Signing digest: `keccak256(unsigned payload)`. Signed payload appends
`yParity, r, s` to the same list. `yParity` is 0 or 1. `r` and `s` must be in
`[1, n-1]` and `s <= n/2` (low-s); the parser rejects non-canonical RLP,
non-minimal integers, trailing bytes, wrong field counts and access lists
(the cold protocol does not support them).

The internal `ColdTxSignature.v` stores the **full ECDSA recovery id** (0–3),
while the serialized EIP-1559 transaction contains only `yParity`. The
verifier checks that `v & 1 == yParity`, parses the raw transaction, compares
every field and the transaction hash, and recovers the signer with secp256k1.
Exactly one recovery candidate must match the paired address. No private key
or seed is stored in a request or response.

The independent fixture is in `verification/fixture.json`; it uses the public
Hardhat/Anvil test mnemonic (`test test ... junk`) and no funded key. The
fixture values are reproduced by ethers.js, not accepted on trust from the
Dart implementation.

## TLS SPKI pinning

`lib/net/privacy_client.dart` performs a normal `SecureSocket.connect` with
standard CA and hostname validation first. If the node has pinned SPKI
hashes, the peer certificate's SubjectPublicKeyInfo is extracted and hashed
with SHA-256; the base64 value must match one of the pins. A wrong pin closes
the connection. A pin cannot make an untrusted chain or wrong hostname
acceptable, and an empty pin list fails closed.

SPKI extraction follows RFC 5280: the subjectPublicKeyInfo is element 6 of
`TBSCertificate` when the explicit `[0]` version field is present, element 5
otherwise. The earlier code used index 7 for v3 certificates, which hashed
the extensions block instead of the public key. `test/tls_pinning_test.dart`
compares the Dart result with OpenSSL's independent extraction.

Pinned HTTP CONNECT is refused before opening a socket; that transport does
not yet enforce pins.

## Process memory hardening (Linux)

`lib/memory_protection.dart` calls the kernel through FFI:

- `prctl(PR_SET_DUMPABLE, 0)` — prevents same-UID `ptrace`/core inspection
  of the wallet process (subject to kernel policy);
- `setrlimit(RLIMIT_CORE, 0)` — no core files;
- `mlockall(MCL_CURRENT | MCL_FUTURE)` — best effort; may fail under a low
  `RLIMIT_MEMLOCK`, and the app reports failure instead of claiming success.

This is not a secure enclave, not encrypted memory, and does not protect
against a compromised OS or a process running as the same user before the
call. `test/memory_protection_test.dart` reads back the real kernel state.

## Preferences and secrets separation

Device settings, watch-only data and cold-wallet records use a separate
password-protected metadata vault. Migration verifies its encrypted copy before
removing legacy preference keys. Known-owner pending transactions are staged
there until the owning wallet is unlocked, then stored in that wallet's vault.
Unknown-owner records stay in metadata. Old blocks, backups, snapshots and
legacy directory copies can retain earlier plaintext.

The live Home history is in memory. Receipts and activity logs use separate
encrypted archives with keys derived from wallet material and the device secret.
Platform secure storage also holds device and other credential material.

## Vault write path

`AppStorage.writeVaultAtomic`: serialize base64 → write `<file>.tmp`
→ flush → `rename(tmp, file)` (atomic on POSIX; unlink+rename fallback on
platforms refusing replace) → `chmod 600` on Linux/macOS. A crash before
the rename leaves the previous vault byte-identical; after the rename, the
new one.

## Erase all data

1. Overwrite vault + `.tmp` with CSPRNG bytes of equal size (best effort;
   flash wear-leveling prevents guarantees) then unlink both.
2. Delete secure-storage keys. This removes the device factor; it does NOT
   make a retained vault copy undecryptable with the password.
3. Remove every preference key the app owns.
4. Clear in-memory caches and UI state.

Recovery afterward requires the 24-word seed phrase. Nothing in the app
can recover funds without it.

## Honest caveats

- The composition (this repo) has no third-party audit. See THREAT_MODEL.
- Argon2id in a Dart VM is software-level: it provides the standard
  64 MiB/t=3 cost per guess; it is not a memory-hardness innovation.
- CSPRNG is `Random.secure()` (getrandom(2) on Linux/Android).
- On-chain data is public; Tor mode protects the transport path only.

---

## `docs/network/NETWORK_GUIDE.md`

# NETWORK_GUIDE.md — Network Configuration and Privacy Guide

**Date**: 2026-11-03
**Baseline Commit**: `68091b06cce3e9c90692e3f632d539ae69734154`

---

## For Users: Choosing Your Connection Mode

### Quick Decision Guide

| Your Situation | Recommended Mode | Why |
|----------------|------------------|-----|
| **Home, trusted network, no privacy concerns** | Direct | Simplest, lowest latency |
| **Corporate/uni network with proxy** | HTTP/HTTPS Proxy | Required by network policy |
| **Public Wi-Fi, want IP privacy** | Tor | Hides IP from RPC; ISP sees only Tor |
| **Censored country, Tor blocked** | Tor Bridge (obfs4) | Bypasses Tor blocking |
| **Running own VPS/node** | Tor → VPS or SOCKS5 → VPS | VPS sees Tor exit / proxy IP |
| **Maximum privacy, technical user** | Strict Privacy + Tor | All traffic forced, fail-closed |
| **Cold signer (offline device)** | Offline Mode | Zero network access |
| **Watch-only companion** | Direct/Tor/Proxy (no keys) | No signing capability |

---

## Connection Mode Details

### 1. Direct HTTPS
- **How it works**: App → TLS → RPC endpoint
- **ISP sees**: RPC hostname (SNI), IP, timing, volume
- **RPC sees**: Your real IP, all requests
- **Setup**: Just enter RPC URL (must be HTTPS)
- **Best for**: Trusted home network, local node

### 2. HTTP/HTTPS Proxy (CONNECT)
- **How it works**: App → HTTP CONNECT → Proxy → TLS → RPC
- **ISP sees**: Proxy IP, CONNECT hostname
- **Proxy sees**: Your IP, destination hostname, all traffic (HTTPS proxy: only CONNECT metadata)
- **RPC sees**: Proxy exit IP
- **Setup**: Settings → Network → Proxy → HTTP/HTTPS → host:port (+ auth if needed)
- **Certificate validation**: Always enforced (no bypass)
- **Best for**: Corporate networks, controlled proxy

### 3. SOCKS5 Proxy
- **How it works**: App → SOCKS5 → Proxy → TLS → RPC
- **ISP sees**: Proxy IP
- **Proxy sees**: Your IP, destination hostname (SOCKS5h), all traffic
- **RPC sees**: Proxy exit IP
- **Setup**: Settings → Network → Proxy → SOCKS5 → host:port (+ auth)
- **DNS**: Remote resolution (no local DNS leak)
- **Best for**: General proxy, SSH tunnels (`ssh -D`)

### 4. Tor (System Daemon)
- **Prerequisites**: `sudo apt install tor` (Ubuntu) or Orbot (Android)
- **Default**: SOCKS5 on `127.0.0.1:9050`
- **How it works**: App → Tor SOCKS5 → 3-hop circuit → TLS → RPC
- **ISP sees**: Tor entry guard IP, encrypted Tor traffic
- **Tor entry**: Your IP
- **Tor exit**: RPC destination IP, TLS handshake
- **RPC sees**: Tor exit node IP
- **Setup**: Settings → Network → Tor → Enable (auto-detects 127.0.0.1:9050)
- **Bridges**: Configure in `/etc/tor/torrc` or Orbot; app just uses SOCKS5
- **Fail-closed**: If Tor stops, requests fail — **no direct fallback**

### 5. Tor Bridges
- **obfs4**: `Bridge obfs4 <IP>:<PORT> <FINGERPRINT> cert=<CERT> iat-mode=0`
- **WebTunnel**: `Bridge webtunnel <IP>:<PORT> <FINGERPRINT> url=<URL>`
- **Configure in**: Tor daemon config (`/etc/tor/torrc`) or Orbot
- **App behavior**: Unchanged — still uses local Tor SOCKS5

### 6. Strict Privacy Mode
- **What it does**: Enforces selected route for **ALL** traffic
- **RPC**: Through route
- **Explorer (BscScan)**: Through route
- **Token metadata**: Through route
- **Price APIs**: Through route (if enabled)
- **Update checks**: none exist in this app
- **Fail-closed**: Any route failure = error shown, no fallback
- **Enable**: Settings → Network → Strict Privacy Mode

### 7. Offline Mode
- **What it does**: Blocks all **app-initiated** network calls (RPC, prices,
  explorer history, node probes). It is a runtime gate, not an OS sandbox; for
  a dedicated air-gapped machine, also run the app under `unshare -n` or a
  systemd unit with `PrivateNetwork=yes` (see `docs/COLD_WALLET.md`).
- **DNS**: Not resolved
- **RPC**: Not polled
- **Tor/Proxy**: Not connected
- **Updates**: Not checked
- **Use case**: Cold signer device, air-gapped operation
- **Enable**: Settings → Wallet Mode → Cold (offline signer) — auto-enables

---

## Per-Node Transport Override

Each RPC node can have its own transport:
- **Inherit** (default): Uses global mode
- **Direct**: This node only — direct HTTPS
- **Tor**: This node only — through Tor
- **Custom Proxy**: This node only — specific SOCKS5

**Configure**: Settings → Nodes → Edit Node → Transport

---

## Node Management

### Adding a Custom Node
1. Settings → Nodes → Add Node
2. **Name**: Descriptive label
3. **URL**: `https://...` (HTTP only for localhost/LAN/.onion)
4. **Network**: Mainnet (56) or Testnet (97)
5. **Transport**: Inherit / Direct / Tor / Custom Proxy
6. **Auth**: Optional Bearer token / Basic auth / Custom headers
7. **Test**: Runs 9-check checklist before saving

### 9-Check Node Test
| Check | Blocks Save If Failed |
|-------|----------------------|
| Reachable | ✅ |
| Correct Chain ID | ✅ |
| Chain Head Freshness | ⚠️ (warning only) |
| Gas Price (eth_gasPrice) | ⚠️ |
| EIP-1559 Fee History | ⚠️ |
| Pending Nonce | ⚠️ |
| eth_call | ⚠️ |
| eth_estimateGas | ⚠️ |
| sendRawTransaction (probe) | ⚠️ (invalid payload — never broadcasts) |

### Strict "Use Only My Node"
- **Enable**: Settings → Nodes → "Use ONLY my node"
- **Behavior**: Exactly one active node; no fallbacks; no built-in doors
- **Fee/Receipt pools**: Only your node (honest single-node badge)

---

## Network Status Dashboard

**Location**: Home tab → Network card

| Indicator | Values | Meaning |
|-----------|--------|---------|
| **Mode** | Direct / HTTP Proxy / HTTPS Proxy / SOCKS5 / Tor / Bridge / Offline | Active connection mode |
| **Route** | VERIFIED / NOT VERIFIED / WARNING / FAILED | Last connectivity test |
| **Tor** | Connected / Not Running / Bridge Configured | Tor daemon status |
| **Proxy** | Connected / Auth Failed / Unreachable | Proxy status |
| **DNS** | Remote / Local / FAILED | DNS resolution path |
| **TLS** | Valid / Pinned / FAILED | Certificate status |
| **RPC** | URL + Chain ID + Last Test | Active endpoint |
| **Strict** | ENABLED / DISABLED | Strict privacy enforcement |

**Never trust a green status unless you ran the test yourself.**

---

## VPS-Through-Tor Setup (Advanced)

**Goal**: Your VPS RPC endpoint sees only Tor exit IP

### On Your VPS
1. Run RPC node (Erigon/Geth/Bor) with HTTPS (Let's Encrypt or self-signed + CA)
2. Restrict access: firewall to Tor exit IPs (optional, but recommended)

### In X Wallet
1. Settings → Nodes → Add Node
2. URL: `https://your-vps.example.com`
3. Transport: **Tor** (or Inherit with global Tor)
4. Test: Must pass all checks
5. Enable Strict Privacy Mode

### What VPS Still Sees
- All RPC methods, parameters
- Queried addresses, submitted transactions
- Timing, volume
- Any API key you provide

**Tor does NOT hide blockchain data** — only your network identity.

---

## Troubleshooting

| Symptom | Likely Cause | Fix |
|---------|--------------|-----|
| "Tor connection failed" | Tor not running | `sudo systemctl start tor` / Open Orbot |
| "Proxy authentication failed" | Wrong user/pass | Check Settings → Proxy → Auth |
| "Certificate validation failed" | Self-signed cert, MITM | Use valid HTTPS; don't disable validation |
| "Chain ID mismatch" | Wrong network selected | Match node to Mainnet/Testnet |
| "DNS leak suspected" | Local DNS before proxy | Ensure SOCKS5h / Tor; disable system DNS |
| "Strict mode blocks everything" | Route down | Check Tor/Proxy status; disable Strict temporarily |
| "Node test: sendRaw failed" | Node doesn't support eth_sendRawTransaction | Use node with full JSON-RPC |

---

## For Developers: Network Architecture

### Code Path
```
UI (Settings) 
  → AppState (network config)
  → RpcService (node pools, health checks)
  → NetworkPrivacyManager (privacy_client.dart)
    → HttpClient.connectionFactory
      → Direct: SecureSocket.connect
      → Proxy: HTTP CONNECT → SecureSocket
      → SOCKS5: socks5_proxy.Socks5Socket
      → Tor: socks5_proxy.Socks5Socket (127.0.0.1:9050)
```

### Key Classes
- **`lib/net/privacy_client.dart`**: `createClientForNode()`, `openPinnedTlsConnection()`, SPKI pinning
- **`lib/rpc_service.dart`**: Node pools, `_selectNodeForRequest()`, `_rpcPostFull()`, `testNodeDeep()`
- **`lib/tor_manager.dart`**: Tor daemon detection, status
- **`lib/app_state.dart`**: Global proxy/Tor config, node book, strict mode

### Adding a New Transport
1. Add `NodeTransport` enum value
2. Implement in `privacy_client.dart::createClientForNode()`
3. Add UI in `settings_page.dart` proxy/Tor dialogs
4. Add test in `test/privacy_dialogs_test.dart` + `test/tls_pinning_test.dart`
5. Document in this guide

---

## Security Checklist for Network Config

- [ ] **HTTPS only** for all RPC/explorer endpoints
- [ ] **Certificate validation enabled** (never disabled)
- [ ] **SPKI pins configured** for critical nodes
- [ ] **Strict Privacy Mode ON** when using Tor/Proxy
- [ ] **Offline Mode ON** for cold signer
- [ ] **No HTTP endpoints** except localhost/LAN/.onion
- [ ] **Proxy/Tor tested** before relying on them
- [ ] **DNS leak test passed** (packet capture)
- [ ] **Chain ID validated** on every connect
- [ ] **No secrets in request bodies** (signing is local)

---

## Evidence Locations

| Test / Verification | Location |
|---------------------|----------|
| TLS pinning (OpenSSL cross-check) | `test/tls_pinning_test.dart` |
| User-Agent scrubbing | `test/ua_scrub_test.dart` |
| Proxy/Tor dialogs | `test/privacy_dialogs_test.dart` |
| Node test checklist | `test/nodes_test.dart`, `test/node_manager_test.dart` |
| Network layer implementation | `lib/net/privacy_client.dart`, `lib/rpc_service.dart` |
| Tor manager | `lib/tor_manager.dart` |

---

*This guide describes the implemented network architecture. Always verify your own configuration with packet captures before trusting privacy claims.*

---

## `docs/PRIVACY.md`

# PRIVACY.md — what this wallet does and does not do with your information

Version 1.0.5 · AGPL-3.0-or-later · Contact: jackh109867@gmail.com

## What we collect: nothing

The wallet has no telemetry, no analytics, no crash reporting, no update
pings, no account, no email. It never calls a server of the developer. The
developer receives nothing, ever. A network capture of a running wallet
shows requests to the RPC nodes and explorer you (or the defaults) selected,
plus optional public price lookups. Price lookups are off by default and are
blocked in cold mode. They send only fixed coin IDs, never an address or
balance.

## What the network layer actually sends

Every HTTP client is constructed in one module (`net/privacy_client.dart`);
`test/data_boundary_test.dart` fails if another construction site appears.
Node proxy passwords, bearer tokens and custom headers are held in the
platform secure store, not in the plain preferences file:

- **No identifying headers.** Requests carry only `content-type:
  application/json` (RPC) or `accept: application/json` (explorer).
  The library default `User-Agent: Dart/x.x (dart:io)` is scrubbed.
- **Tor route (optional, off by default):** with "Route traffic through Tor"
  enabled, the same requests are tunnelled through a local SOCKS5 connector
  (Tor SocksPort, e.g. `127.0.0.1:9050`; Orbot on Android). There is NO
  fallback to a direct connection — if the proxy is down, network calls
  simply fail. Bridges (obfs4/WebTunnel) are configured inside tor/Orbot
  itself; the wallet only needs the local SOCKS port.
- **DNS:** with Tor enabled, hostnames resolve through SOCKS5.
- **Timing:** proxy round trips add latency; the fee engine derives its
  "seconds per block" expectations from realrpc measurements, never from
  hardcoded tables.

## What an RPC node can and cannot learn

CAN see:

- your IP address or Tor exit's IP (when node privacy is on, it sees the
  Tor exit, not you);
- every question you ask it — balance, nonce, gasprice, chain, block,
  fee history, broadcast of signed transactions — and can associate those
  with the addresses involved;
- timing and sequencing of your questions.

CANNOT see:

- your seed words or private keys (nothing leaves the device — signing is
  local; the payload broadcast is opaque);
- what a transaction means to you (mempool observers see data, not context);
- anything above HTTPS payload length/timing when Tor is on.

The wallet narrates all of this in plain words inside Settings → RPC nodes,
shows a **one-time warning per node** before you add one, and offers
**strict mode** (talk ONLY to your chosen node; no fallback doors).

## Where your data lives

- **Vault (encrypted):** `bnb-wallet-vault.bin` — seed/keys sealed with
  XChaCha20-Poly1305 under an Argon2id-derived key (64 MiB, t=3, p=4).
- **Receipt archive (encrypted):** `bnb-wallet-receipts.bin`, key derived
  from wallet secret + a device drawer secret, envelope `BNBRCPT1`. Writes
  exceeding 5 MiB are refused rather than discarding older receipts.
- **Encrypted device metadata:** settings, watch-only addresses, cold pairing
  and replay records are protected by a separate password. Pending transactions
  with known owners move into their wallet vault when it is unlocked. Unknown
  owners remain in metadata. Legacy preferences are removed after verification,
  but old blocks, snapshots and backups can retain plaintext.
- **API keys** (optional BscScan key): secure on-device storage.
- **Encrypted activity log:** `bnb-wallet-log.bin`, envelope `BNBLOG01`,
  XChaCha20-Poly1305 under a key derived from the wallet key and the device
  drawer secret. Capped at 5 MB / 10 000 entries. It records network, fee,
  transaction and lock events for the in-app Logs screen (Simple and Expert
  views). Signed transactions and secret material are never written to it.
- **Raw RPC panel:** the last 50 request/response pairs are kept in memory
  only for "View raw request", never on disk.
- **Watch-only profile:** its address is stored in encrypted device metadata.
  There is no key or seed for it on this device.

## Backups

Nothing the wallet stores is uploaded anywhere by it. There is no cloud
backup, no export push, no sync. Exports (node phone book JSON) go to your
clipboard or file only when you trigger them.

## Third parties

- You choose (or accept by default) which RPC operators you talk to; the
  wallet ships no exclusive agreement with any of them.
- The explorers named in the trusted-source list (`assets/token_sources.json`)
  are for token due-diligence in your browser — the wallet does not fetch
  them by itself.
- Components and versions are listed in `docs/SBOM.json`.

## Who writes this wallet

One maintainer (jackh0006, jackh109867@gmail.com). The code is AGPL-3.0-or-
later; build and verify it yourself (see the About screen and the README).
No third-party audit exists yet — the threat model documents this openly.

---

## `docs/DATA_CONTROL.md`

# Data Control and AI Boundary

This page documents where wallet data lives, what leaves the device, and why the
builder or an AI coding assistant has no runtime control over user funds.

## Local-only data

| Data | Location | Encrypted |
|---|---|---|
| Vault | `~/.local/share/bnb-wallet/bnb-wallet-vault.bnb` (or custom path) | Yes |
| Device secret | OS secure storage / local drawer | Yes |
| Activity log | App data directory | Yes |
| Receipts | Next to the vault file | Yes |
| Public preferences | App data directory | No secrets |
| Recovery phrase | Shown locally, never transmitted | Not stored in plaintext |

Code references:

- `lib/storage.dart` — local path resolution, atomic writes, permissions.
- `lib/vault.dart` — vault envelope and authentication.
- `lib/kdf.dart` — Argon2id parameters.
- `lib/encrypted_log_store.dart` — encrypted activity log.
- `lib/receipt_store.dart` — encrypted receipts.
- `lib/net/privacy_client.dart` — the network choke point.

## What leaves the device

The app sends only what is required for the selected action:

- JSON-RPC calls to the configured node (balances, nonces, fees, broadcast).
- Optional explorer history requests to BscScan when the user adds an API key.
- A public USD price request to `api.coinmarketcap.com`, with fallback to
  `api.coingecko.com`, `api.binance.com`, or `api.coinbase.com`, containing only
  fixed public coin symbols/IDs. No address, balance, vault, or identifier is sent.
- A public-IP echo request to `api.ipify.org` made only when the user runs the
  privacy, proxy, or external Tor route test. It sends no wallet data.
- No account registration, analytics, ads, telemetry, or AI service calls.

There is no builder-controlled upload endpoint in the application.

## AI boundary

- The app does not call an AI service.
- No AI model receives the vault, private keys, recovery phrase, password, or
  signing material.
- The AI coding assistant works on the public source repository; it has no
  runtime channel into a user's device or wallet.
- The app contains no telemetry SDK and no remote-control channel.
- The user can run the wallet with networking disabled, use Tor/SOCKS, or point
  it at a local node.

This is a design boundary backed by code inspection and the dependency inventory.
It is not a claim that a compromised device, operating system, or browser can
never be attacked.

## How to verify

```bash
# No analytics SDK in the locked dependency inventory
grep -iE "firebase|analytics|sentry|amplitude|mixpanel|segment" \
  pubspec.lock verification/package-lock.json || true

# Secret scan of the current tree
bash scripts/secret-scan.sh

# Dependency and SBOM inventory
python3 scripts/license-check.py
python3 scripts/sbom.py --out docs/SBOM.json

# Inspect the network choke point and RPC call sites
grep -RIn "HttpClient\|IOClient\|http\." lib/net lib/rpc_service.dart
```

## User control

- The user chooses the RPC node and can add a local node.
- The user chooses Tor, SOCKS5, SOCKS5h, or HTTP CONNECT.
- The user can freeze signing, set a recipient allowlist, and set a
  per-transaction limit.
- The user can erase local data from the app.

## Scope

This document describes the code and packaging boundary. It does not replace an
independent audit or a device-level threat model. See
[RISK_CONTROLS.md](RISK_CONTROLS.md) for operating controls.

---

## `docs/CLAIM_REGISTER.md`

# Claim register — X Wallet 1.6.0

> **Historical document.** This records an earlier version or assessment.
> The current self-audited candidate is testnet-only. Use newly created test
> keys and testnet assets only. Current behavior and open findings are in the
> [candidate release notes](releases/1.6.1.md).


Status: internal, evidence-based review. This is **not** an independent audit.
A claim is marked **PROVEN** only when a test, script, or CI job fails if the
claim becomes false. **PARTLY** means some evidence exists but does not cover
the whole claim. **DOWNGRADED** means the wording was changed to what the
evidence supports. **UNPROVEN** means no evidence exists here.
**DISPROVEN** means the code contradicted the claim before this release.

| ID | Claim | Source | Evidence (1.6.0) | Status |
|---|---|---|---|---|
| C1 | Vault uses Argon2id 64 MiB, t=3, p=4 | README, CRYPTO | `test/kdf_production_test.dart`; `lib/vault.dart`; floor enforced on read | PROVEN |
| C2 | Vault encrypts with XChaCha20-Poly1305 and an authenticated header | README, CRYPTO | `test/vault_test.dart`, `test/vault_header_validation_test.dart` | PROVEN |
| C3 | The vault has two independent wrappers | README, CRYPTO | Format: two AEAD boxes around the same DEK (`lib/vault.dart`). Either factor alone opens the payload. | DOWNGRADED: the device secret is defense-in-depth, not a required second factor |
| C4 | A copied vault is inert without the device secret | CRYPTO, THREAT_MODEL | False when the password is known; the device secret is a co-located 0600 file on Linux | DOWNGRADED |
| C5 | Deleting the device secret is crypto-erasure | THREAT_MODEL, settings UI | Removes the app's device path, but a retained vault + password remains decryptable | DOWNGRADED |
| C6 | Backups can be restored on another device | README, settings | New `BNBBKP01` portable envelope; `test/portable_backup_test.dart` restores with a fresh device secret | PROVEN |
| C7 | Backup rejects wrong password, tamper and truncation | README | `test/portable_backup_test.dart` | PROVEN |
| C8 | v1 `BNBVL003` vaults stay readable | CRYPTO | `test/vault_test.dart` legacy cases | PROVEN |
| C9 | v1 import migrates to v2 on save | CRYPTO | Import path re-encrypts under the current device secret; no dedicated v1-import test | PARTLY |
| C10 | A PIN is Argon2id-hashed with exponential backoff | SECURITY_CLAIMS | `lib/security.dart`, `lib/workers.dart`; no full backoff test | PARTLY |
| C11 | A missing PIN record fails closed | new | `lib/security.dart`; `test/node_secret_storage_test.dart` | PROVEN |
| C12 | No secret is written to the activity log | README | `test/log_canary_test.dart` | PROVEN |
| C13 | The recovery phrase/private key is never copied without warning | README | Reveal dialogs warn and clear after 15 s; the ordinary copy helper refuses secret-looking text and secret labels | PROVEN (explicit reveal only) |
| C14 | BIP-39/32/44 derivation is correct | README | Known junk-mnemonic vector, path tests, EIP-55 vectors; no official BIP-39/32 JSON vectors | PARTLY |
| C15 | ECDSA uses RFC-6979 and low-s | CRYPTO | web3dart/pointycastle; cold codec high-s test; one ethers.js fixture | PARTLY |
| C16 | Cold signed bytes are independently cross-checked | README | `verification/verify.cjs` validates one static fixture and 8 substitutions; it does not execute the Dart codec | PARTLY |
| C17 | Transaction review binds recipient, value, chain, fees, calldata, nonce and sender | README | `test/send_intent_test.dart`; `test/audit_regressions_test.dart` (nonce and sender substitutions refused) | PROVEN |
| C18 | Transaction review checks the nonce and sender | README | `lib/send_intent.dart` compares the reviewed nonce/sender with the exact signed object; `test/audit_regressions_test.dart` | PROVEN |
| C19 | An uncertain broadcast cannot be retried into a second payment | new | Signed bytes persisted before broadcast; unknown rows block sends; `test/hardening_regressions_test.dart` covers the state model | PROVEN (state model) |
| C20 | Cancel works | README | Explicit zero value; `test/hardening_regressions_test.dart` verifies the signature check | PROVEN |
| C21 | Freeze/allowlist applies to every signing path | README | Send and speed-up/cancel call the policy; the cold path does not yet | PARTLY |
| C22 | ERC-20 `approve` shows the spender | new | `test/hardening_regressions_test.dart` | PROVEN |
| C23 | Unlimited approvals are flagged | README | Threshold raised to 2^255; test present | PROVEN |
| C24 | A token with a known symbol on an unknown contract is unverified | README | `test/hardening_regressions_test.dart`; `test/token_registry_test.dart` | PROVEN |
| C25 | The offline signer has no network path | README, NETWORK_GUIDE | Cold mode blocks RPC, prices and explorer history; the binary still links network code | DOWNGRADED: cold mode is enforced at runtime, not by a separate import graph |
| C26 | Tor/proxy fails closed, with no direct fallback | README, PRIVACY | Transport rebuilt after init (`privacy_startup_test`); a dead SOCKS port fails instead of connecting direct; the Tor setup dialog still offers an explicit user fallback | PARTLY |
| C27 | No request carries a User-Agent or device identifier | PRIVACY | `test/ua_scrub_test.dart`; RPC headers are only content-type | PROVEN (current client) |
| C28 | A network capture shows only RPC and explorer requests | PRIVACY | False before 1.5.3: price APIs ran by default. Now prices are off by default and gated in cold mode | DOWNGRADED and fixed |
| C29 | There is no telemetry, analytics, ads or AI SDK | README | `test/data_boundary_test.dart` now checks `pubspec.yaml` **and** `pubspec.lock` | PROVEN |
| C30 | All outbound HTTP construction is in one module | README, DATA_CONTROL | `test/data_boundary_test.dart` checks `HttpClient(`, `IOClient(`, `http.Client(`, `http.get/post`, sockets and launch sites against an allowlist | PROVEN (construction sites) |
| C31 | RPC responses are bounded and methods are allowlisted | new | `lib/rpc_service.dart` (2 MiB cap, method set); adversarial test | PROVEN |
| C32 | RPC URLs reject credentials and cloud metadata targets | new | `lib/models.dart`; `test/rpc_adversarial_test.dart` | PROVEN |
| C33 | Node proxy passwords and tokens are not in plain preferences | README, PRIVACY | Secure-store cache, legacy migration, sanitized export; `test/node_secret_storage_test.dart` | PROVEN |
| C34 | Erase-all removes every vault, the log and orphaned temp files | README | `test/erase_flow_test.dart` now includes log and `.dest-<hex>` files | PROVEN |
| C35 | Up to three independent vaults, each with its own password | new | `test/multi_vault_test.dart` | PROVEN |
| C36 | Pending transactions are scoped to the active vault | new | `test/multi_vault_test.dart` | PROVEN |
| C37 | Release artifacts are signed and hashes match | README | `.deb`/APK GPG signatures verified; `SHA256SUMS` matches assets; post-release verifier imports the published key | PROVEN (1.5.5 artifacts) |
| C38 | The build is reproducible | README | Two clean builds at the same fixed path match (`440aff80…8e08`); no independent-machine rebuild | PARTLY |
| C39 | Android hardening (FLAG_SECURE, R8, native Argon2) | README | Source/CI greps; no physical-device run | PARTLY |
| C40 | Android 1.5.3 and later use a new signing key | new | `apksigner` fingerprint recorded below | PROVEN (artifact) |
| C41 | No independent audit exists | SECURITY | Stated plainly in the release notes, evidence and handoff | PROVEN (disclaimer) |
| C47 | Ethereum mainnet and Sepolia are supported | README | Chain registry, shared EVM path, explorer and signing tests; no live-node run yet | PARTLY |
| C48 | Ethereum USDT, USDC and XAUT defaults use canonical contracts | README | `DefaultTokens.ethereum`; `test/chains_test.dart`; user must still verify the issuer page | PROVEN (constants) |
| C49 | BscScan and Etherscan keys are isolated per chain | README | `test/chains_test.dart`, `test/explorer_history_test.dart` | PROVEN |
| C50 | A pinned price provider never silently falls back | README | `test/price_provider_test.dart` | PROVEN |
| C51 | Cold signing binds the Ethereum chain ID | README | `test/ethereum_signing_test.dart` (EIP-155 vector and cold chain-1) | PROVEN |
| C52 | Hardware wallet and multisig custody exist | README | Not implemented; no claim is made | NOT IMPLEMENTED |
| C42 | Large amounts are safe | README/risk | No evidence; explicitly not claimed | DISPROVEN as a claim; removed |
| C43 | “Erase all data” removes pre-1.2 data directories | README | `lib/storage.dart` includes legacy application-data directories and their vault/device secret; no dedicated regression test yet | PARTLY |
| C44 | Cold pairing fingerprint binds the chain and every address | README | `WalletCore.computeFingerprint`; `test/audit_regressions_test.dart` shows a substituted address changes it | PROVEN |
| C45 | Custom RPC headers cannot add tracking or credentials | README | `lib/net/privacy_client.dart` rejects cookies, referer/origin, authorization, API keys, host/framing headers, CR/LF and oversized values; no dedicated regression test yet | PARTLY |
| C46 | Android file import is bounded | README | `MainActivity.kt` caps imports at 8 MiB; built and signed, but no physical-device test | PARTLY |

## Android signer

- 1.5.3 signer SHA-256: `2a96a384eb0db55bb4fb0fb2107df386ecc595b38bc46225ef9b18309d93ba9a`
- 1.5.1 signer (`db12869c…9748d3`): **not** the 1.5.3 identity. Android will
  refuse an in-place upgrade from 1.5.1 to 1.5.3 because the certificate is
  different. Back up the vault (portable backup) before uninstalling 1.5.1.
- Historical compromised signer (`10c13aa9…25b85`): denylisted.

## What is still not proven here

- Independent professional audit.
- Independent rebuild on another machine.
- Physical two-device cold signing.
- Real screen-reader session.
- Android device run of the new APK.
- Coverage-guided fuzzing and a 30–60 minute soak test.
- That the Tor setup dialog never offers a direct fallback; it currently
  offers an explicit user switch.
- The cold-signing UI checks spending policy. The underlying signing service
  relies on caller-supplied authorization and does not enforce it independently.

See `docs/PROOF_MATRIX.md` for the command behind each row.

---

## `docs/PROOF_MATRIX.md`

# Proof matrix — X Wallet 1.5.3

Each row maps a claim from `docs/CLAIM_REGISTER.md` to the command that fails
when the claim is false. Run from the repository root.

| Claim | Command | What failure means |
|---|---|---|
| C1 KDF parameters | `flutter test test/kdf_production_test.dart` | Parameters drifted or native/pure disagree |
| C2/C3 vault format | `flutter test test/vault_test.dart test/vault_header_validation_test.dart` | Header, nonce, wrapper or downgrade behavior changed |
| C6/C7 portable backup | `flutter test test/portable_backup_test.dart` | Backup no longer restores, or accepts tamper/truncation |
| C8/C9 v1 read/import | `flutter test test/vault_test.dart test/vault_import_rollback_kdf_test.dart` | Legacy vaults stop reading or import rollback breaks |
| C11 PIN fails closed | `flutter test test/node_secret_storage_test.dart` | A missing PIN record unlocks |
| C12 log canary | `flutter test test/log_canary_test.dart` | A secret appears in the encrypted log in plaintext |
| C14/C15 derivation/signing | `flutter test test/wallet_core_test.dart test/cold_tx_codec_test.dart` | A vector or signature property changes |
| C16 ethers cross-check | `cd verification && npm ci && node verify.cjs` | The independent fixture no longer matches |
| C17/C18 review binding | `flutter test test/send_intent_test.dart test/cold_wallet_protocol_test.dart` | A reviewed field can change before signing |
| C19/C20 broadcast/cancel | `flutter test test/hardening_regressions_test.dart` | Unknown broadcast state or cancel verification regresses |
| C22/C23/C24 approvals/tokens | `flutter test test/hardening_regressions_test.dart test/token_registry_test.dart` | Spender hidden, unlimited threshold wrong, spoof accepted |
| C25 cold mode | `flutter test test/price_service_test.dart test/privacy_startup_test.dart` | Cold mode starts a network client |
| C26 proxy fail-closed | `flutter test test/privacy_startup_test.dart test/tls_pinning_test.dart` | A configured Tor route falls back direct |
| C27 headers | `flutter test test/ua_scrub_test.dart` | A User-Agent or identifying header appears |
| C29 dependency ban | `flutter test test/data_boundary_test.dart` | A telemetry/analytics/AI package is locked |
| C30 egress construction | `flutter test test/data_boundary_test.dart` | A new HTTP/socket/launch site appears outside the allowlist |
| C31/C32 RPC limits/URLs | `flutter test test/rpc_adversarial_test.dart` | Oversized/malformed/untrusted RPC is accepted |
| C33 node credentials | `flutter test test/node_secret_storage_test.dart` | A credential is written to plain preferences or export |
| C34 erase-all | `flutter test test/erase_flow_test.dart` | A vault, log or temp file survives erase |
| C35/C36 multi-vault | `flutter test test/multi_vault_test.dart` | Vaults leak into each other or password checks fail |
| C37 signatures/hashes | `bash scripts/verify-release-signature.sh` and `sha256sum -c SHA256SUMS` | A release artifact or signature is wrong |
| C39 Android source hardening | `bash scripts/test_android_hardening.sh` | A manifest/gradle hardening marker disappears |
| C40 Android signer | `apksigner verify --print-certs <apk>` and `bash scripts/verify-android-signer.sh <apk> --allow <fpr> --deny release/android-signer-denylist.txt --require-deny` | The APK is signed by an unapproved key |
| Formatting | `dart format --output=none --set-exit-if-changed lib test tool` | Source is not formatted |
| Static analysis | `flutter analyze --no-pub` | A type or lint error exists |
| Full suite | `bash scripts/test-suite.sh` | Any test file fails or times out |
| Secret scan | `bash scripts/secret-scan.sh` | A keystore/private key pattern is tracked |
| Inventory | `python3 scripts/test_inventory.py --check` | A test file is missing from the matrix |
| Branding | `python3 scripts/check_branding.py` | The display name or version drifts |
| Release identity | `python3 scripts/check_release_identity.py` | Manifest/SBOM/evidence no longer bind to the commit |

## Commands that are NOT yet proof

- `test/rpc_adversarial_test.dart` injects an `http.Client`; it does not capture
  real TLS traffic.
- `test/tls_pinning_test.dart` calls the pin helper directly; it does not prove
  every node path is pinned.
- `verification/verify.cjs` validates a static fixture; it is not a live
  differential test of the Dart encoder.
- There is no `strace`/network-namespace artifact in the repository yet.

---

## `docs/HARDENING_REPORT.md`

# Hardening report — X Wallet 1.5.3

> **Historical document.** This records an earlier version or assessment.
> The current self-audited candidate is testnet-only. Use newly created test
> keys and testnet assets only. Current behavior and open findings are in the
> [candidate release notes](releases/1.6.1.md).


Date: 2026-11-10
Scope: the 1.5.1 source at `v1.5.1`, hardened into 1.5.3.
This is an internal self-review, **not** an independent audit.

## Result

| Area | Before 1.5.3 | 1.5.3 | Evidence |
|---|---|---|---|
| Recovery | Backup required the old device secret; a new device could not restore it | `BNBBKP01` portable backup restores with the password only | `test/portable_backup_test.dart` |
| Multiple vaults | One active vault file | Up to three independent vaults with separate passwords; pending rows scoped per vault | `test/multi_vault_test.dart` |
| Password change | Implemented but unreachable in the UI | Settings → Vaults → Change password | `test/multi_vault_test.dart` |
| Uncertain broadcast | Signed hash discarded; retry could pay twice | Signed bytes persisted before broadcast; unresolved rows block sends and are checkable | `lib/screens/send_page.dart`, `test/hardening_regressions_test.dart` |
| Cancel | Always failed verification | Signs an explicit zero value | `test/hardening_regressions_test.dart` |
| ERC-20 approval | Spender hidden; only exact 2^256-1 flagged | Spender displayed, 2^255 threshold, `increaseAllowance`/`transferFrom` decoded | `test/hardening_regressions_test.dart` |
| ABI decoding | `transfer`/`approve` address words rejected as invalid | Last 20 bytes of the ABI word are used | `test/hardening_regressions_test.dart` |
| Token spoofing | Exact "USDT" on a fake contract passed silently | Always unverified | `test/hardening_regressions_test.dart` |
| Tor/proxy startup | Transport built before prefs, silently direct | Rebuilt after init; dead SOCKS fails closed | `test/privacy_startup_test.dart` |
| Cold mode | Prices still ran at startup | All app-initiated calls gated; USD off by default | `test/privacy_startup_test.dart` |
| Node credentials | Proxy passwords/tokens in plain preferences | Secure store; export strips them | `test/node_secret_storage_test.dart` |
| RPC trust | Unbounded responses, any method, credential URLs | 2 MiB cap, method allowlist, URL policy | `test/rpc_adversarial_test.dart` |
| Erase | Log and orphan temp files survived | All vaults, log and `.dest-<hex>` files removed | `test/erase_flow_test.dart` |
| Branding | Version could appear in the display name | Gate enforces "X Wallet" exactly | `scripts/check_branding.py` |
| Android signer | 1.5.1 identity | New 1.5.3 identity (see claim register) | `apksigner` |

## Bugs fixed with a regression test

1. Tor/proxy silently bypassed after restart (privacy).
2. Cold mode still called price APIs (privacy/offline claim).
3. Uncertain broadcast could be retried with a new nonce (double payment).
4. Cancel could never pass verification.
5. Standard ERC-20 `transfer`/`approve` review threw "Invalid EVM address".
6. `approve` hid the spender and only flagged the exact maximum.
7. An exact known symbol on a fake contract was not marked unverified.
8. Node proxy passwords and tokens were stored in plain preferences and exported.
9. `eraseAllData` left the activity log and crash-orphaned temp files.
10. PIN verification returned true when the PIN record was missing.
11. Backup could not be restored on a new device.
12. Android keyring could mint a replacement secret over an existing vault
    (documented; a test still requires a platform-channel harness).

## Claims downgraded or removed

- "The offline signer has no network path" → cold mode blocks all
  app-initiated calls; the binary still links network code. See
  `docs/CLAIM_REGISTER.md` C25.
- "Device-bound double wrapper; both factors required" → the password wrapper
  opens the payload; the device wrapper is defense-in-depth (C3/C4).
- "Crypto-erasure" → deleting the device secret does not make a retained vault
  plus password undecryptable (C5).
- "Nonce is checked before signing" → it is displayed and used, but
  `SendIntent.verify` has no nonce parameter (C18).
- "91/100" → 70/100 internal self-assessment; no audit credit (C41).

## Remaining blockers

- Independent audit, independent rebuild, physical cold-device test, real
  screen-reader session, Android device run.
- The cold-signing UI checks spending policy. The underlying signing service
  relies on caller-supplied authorization and does not enforce it independently.
- Strict release gate and release-signed Android CI.
- Coverage-guided fuzzing and a soak test.

**This wallet is NOT approved for large amounts until the independent audit
and the human-only items are complete.**

---

## `docs/HARDENING_BASELINE.md`

# Hardening baseline — 1.5.3

All figures below are from commands run in this workspace on 2026-11-10.
Commands that could not run are marked **NOT RUN HERE**, never guessed.

## Source state

- Repository: `jackh0006/X-Wallet`
- Base: `v1.5.1` (`f3a955a8b305229ced408b9ba6e19df78afa66d0`)
- Working branch: `hardening/1.5.3`
- Version: `1.5.3+15`

## Static checks

| Check | Command | Result |
|---|---|---|
| Formatting | `dart format --output=none --set-exit-if-changed lib test tool` | **PASS** — 127 files, 0 changed |
| Static analysis | `flutter analyze --no-pub` | **PASS** — "No issues found" |
| Branding | `python3 scripts/check_branding.py` | **PASS** — "Branding: PASS (X Wallet; compatibility identifiers preserved)" |
| Test inventory | `python3 scripts/test_inventory.py --check` | **PASS** — 67 files, 382 declarations |
| Secret scan | `bash scripts/secret-scan.sh` | **PASS** — current tree clean |
| Dependency audit | `python3 scripts/dependency-audit.py` | **PASS** — no advisory flags |
| SBOM | `python3 scripts/sbom.py` | regenerated for 1.5.3 |
| Full suite | `bash scripts/test-suite-fast.sh` | **PASS** — 66 non-integration files, 382 declarations |

## New regression tests added

| File | Declarations | Proves |
|---|---:|---|
| `test/hardening_regressions_test.dart` | 9 | Pending recovery state, cancel verification, approve spender, unlimited threshold, token spoofing, clipboard guard, price defaults |
| `test/multi_vault_test.dart` | 6 | Three vaults, create/switch/rename/delete, password change, pending isolation |
| `test/portable_backup_test.dart` | 5 | Portable backup round-trip, wrong password, tamper, truncation, fresh-device restore |
| `test/privacy_startup_test.dart` | 2 | Transport rebuilt after prefs load; USD prices off by default |
| `test/node_secret_storage_test.dart` | 3 | Node credentials absent from plain prefs, export strips them, PIN fails closed |

## Targeted runs completed

| Command | Result |
|---|---|
| `flutter test test/hardening_regressions_test.dart` | PASS |
| `flutter test test/multi_vault_test.dart` | PASS (6/6) |
| `flutter test test/portable_backup_test.dart` | PASS (5/5) |
| `flutter test test/privacy_startup_test.dart` | PASS (2/2) |
| `flutter test test/node_secret_storage_test.dart` | PASS (3/3) |
| `flutter test test/erase_flow_test.dart` | PASS |
| `flutter test test/data_boundary_test.dart test/rpc_adversarial_test.dart` | PASS (11/11) |
| `flutter test test/cold_wallet_test.dart test/cold_wallet_protocol_test.dart test/send_intent_test.dart` | PASS (53/53) |

## Known limits of this baseline

- Windows, macOS and physical Android are not run here.
- `unshare -rn` is blocked in this container, so the OS-enforced offline
  launcher cannot be exercised here; it is shipped fail-closed and must be
  tested on a host with user namespaces enabled.
- No packet capture or `strace` artifact is recorded.
- No independent rebuild or audit is claimed.

---

## `docs/SECURITY_SCORECARD.md`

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

---

## `docs/KNOWN_LIMITATIONS.md`

# Known Limitations

| ID | Limitation | Status |
|---|---|---|
| LIM-001 | A same-user process with write access to the wallet directory can race filesystem operations. Linux verifies destination device/inode against the committed descriptor immediately after rename, but no pathname check can prevent a replacement after that final check (or after return). The 0700 application data directory is the primary boundary. | Documented residual risk |
| LIM-002 | Non-Linux uses a less capable `dart:io` storage pipeline. | Not release-verified |
| LIM-003 | Directory fsync failure after rename leaves crash durability uncertain. | Explicitly surfaced; never reported as verified durability |
| LIM-004 | Hardware-wallet integration is outside the 1.x product scope. Cold/offline signing is the supported isolation path. | Out of scope |
| LIM-005 | Clean install/launch/upgrade/uninstall passes in the Ubuntu 24.04 CI smoke test (run `42302764476`), but a full interactive UI walkthrough and Debian/Fedora installs are still untested. | Partially verified |
| LIM-006 | A historical Android release keystore was exposed in public Git history. The current signer is `2a96a384…3ba9a`, the historical `10c13a…25b85` is in `release/android-signer-denylist.txt`, and rotation is verified for the sideloaded APK line. Users who skip signer verification can still install a forged APK. | Rotation verified; residual distribution risk documented |
| LIM-007 | Linux now uses a shared nonblocking `flock(2)` advisory lock on a no-follow, 0600 object in the app-data directory for vault and encrypted-log operations. It coordinates cooperating wallet processes only; it does not stop a same-UID program that ignores locks or replaces the lock pathname after the bounded identity check. Non-Linux remains process-local only. Independent-process race and crash-kill coverage is still incomplete. | Partially tested; release blocker |
| LIM-009 | This wallet has **no independent third-party security audit**. The self-audit, tests, SBOM, and gate are engineering evidence, not an audit opinion. | Unverified |
| LIM-010 | The wallet only builds plain transfers. It has no token-approval or unlimited-allowance UI, so that class of approval abuse is absent today. Adding approvals later requires an explicit cap and a separate review. | Scope limitation |
| LIM-011 | Dart strings and garbage-collected memory cannot be reliably zeroised. `mlockall` is best-effort and `PR_SET_DUMPABLE=0`/core-limit are Linux-only. No secure-erase guarantee is made. | Documented residual risk |
| LIM-012 | Balances, nonces, fees, and history are trusted from the selected RPC endpoint. No light-client or Merkle-proof verification is implemented; a lying endpoint can mislead the review screen, though it cannot forge a local signature. | Documented residual risk |
| LIM-013 | Bit-for-bit reproducibility passes only when both builds use the same absolute path (Flutter embeds `libapp.so`/plugin paths). Two clean 1.5.5 builds at `/tmp/bnb-repro-1.5.5` matched (`440aff80…8e08`), but builds at different paths differ. An independent-machine proof is still required. | Partially verified; documented constraint |
| LIM-014 | Linux camera QR scanning is not implemented. Offline cold-wallet transport is file/paste plus QR **display** only. | Not implemented |
| LIM-015 | Ethereum support shares the EVM engine and is covered by chain, explorer, signing and UI tests, but it has not been exercised against a live Ethereum node or a physical device in this environment. | NOT TESTED against live Ethereum |
| LIM-016 | Hardware-wallet integration is not implemented. No proprietary protocol was invented. | Not implemented |
| LIM-017 | Multisignature/threshold custody is not implemented. A password-protected vault is not multisig security. | Not implemented |
| LIM-018 | The cold signer builds EIP-1559 type-2 transactions only. Legacy-fee transactions are available on the hot path. | Scope boundary |
| LIM-019 | Ethereum history requires an Etherscan API key; BNB history requires a BscScan key. Keys are per chain and optional. | Documented |
| LIM-020 | A pinned price provider that fails leaves the last prices visible and marks them stale; it never silently switches. | Documented behaviour |
| LIM-021 | Default Ethereum token contracts are canonical at the time of writing; token metadata must still be verified by the user. | User verification required |

---

## `docs/BACKUP_AND_RECOVERY.md`

# Backup and Recovery

**Scope:** the encrypted local vault, the portable backup, and recovery.
The vault file itself is device-bound; a portable `BNBBKP01` backup depends on
its password only and restores on a new device. The recovery phrase remains the
ultimate backup for HD accounts.

## What is backed up

- Encrypted vault file: `bnb-wallet-vault.bnb` (`BNBVL004` v2).
- Portable backup: `BNBBKP01`, Argon2id + XChaCha20-Poly1305, password only.
  It contains the encrypted account list and restores on a fresh install.
- Encrypted receipt archive and activity log are local; they are not required
  to recover funds.
- The device secret is **not** in the backup. It lives in the platform secure
  store or the Linux owner-only drawer. The portable backup deliberately does
  not need it.

## Canonical recovery procedure

1. Stop the wallet.
2. Keep the original vault file untouched.
3. On a clean installation, choose **Import wallet → recovery phrase**.
4. Enter the 12/24 words in the correct order. Never type them into a website,
   chat, terminal, or support message.
5. Confirm the derived address against an independent record.
6. Send a small test amount before relying on the restored wallet.

Do not restore by copying only the vault file to another machine: the
device-bound wrapper will not open without that machine's device secret. Use
**Export portable backup** instead; it is designed for exactly this case.

## Backup verification

- The portable backup must decrypt with its password on a fresh device and
  re-encrypt under the new device secret.
- A failed export must never replace a known-good backup.
- A failed import must leave the original vault byte-identical; this is covered
  by `test/vault_import_rollback_kdf_test.dart`.
- A wrong password, truncated file, corrupted tag, or modified header must fail
  closed with a generic error.

## Tested

- Vault v2 round-trip, wrong password, wrong device secret, fresh nonce.
- Portable backup round-trip, wrong password, tamper, truncation, and restore
  on a fresh device (`test/portable_backup_test.dart`).
- v1 migration and truncated-header rejection.
- Atomic write, rollback injection, post-commit verification failure.
- Import rollback and concurrent serialization.

## Not tested

- End-to-end UI restore on a clean physical machine (the unit test models a
  fresh device secret, not a full desktop run).
- Disk-full and power-loss recovery on a physical device.
- Backup media failure and long-term paper degradation.

## Recovery limitations

- There is no support recovery, no key escrow, and no password reset.
- Losing both the recovery phrase and the vault password loses the funds.
- A compromised OS can capture the phrase while it is displayed.
- Do not store the phrase in a photo, cloud note, password manager, or chat.

---

## `docs/COLD_WALLET.md`

# Cold Wallet Mode — operator and developer guide

Status: self-audited, testnet-only pre-release. Use newly created test keys
and testnet assets only. Do not use keys that protect real funds. Select a
testnet explicitly because the application also exposes mainnet networks.
The testnet-only policy is guidance and is not enforced by the app. The security assessment is in [`SECURITY_AUDIT.md`](../SECURITY_AUDIT.md).

## Mode behavior and boundaries

- The **cold signer** holds the seed/private key in process memory only while
  unlocked. The app puts `RpcService` offline and the network gate closes
  registered clients. Device-wide isolation requires separate controls. It never prepares or broadcasts a transaction.
- The **online companion** holds **no seed and no private key**. It prepares
  an unsigned EIP-1559 request, imports the cold device's signed response,
  independently re-verifies every byte, and only then broadcasts.
- Pairing exports **public addresses only** (plus an optional public xpub).
  No mnemonic, private key, passphrase or vault password crosses the QR/file
  channel.
- A signed response is bound to one request id and one exact set of fields.
  Replay, field substitution, expiry, wrong signer, wrong chain and already
  broadcast bytes are refused.

## The two roles

| Role | Holds | Network | Can sign | Can broadcast |
|---|---|---|---|---|
| Hot (normal) | seed/key while unlocked | yes | yes | yes |
| Cold (offline signer) | seed/key while unlocked | **no** | yes, offline | **no** |
| Online (companion) | public pairing only | yes | **no** | yes, after verification |

Switching modes:

1. Settings → Wallet mode → **Cold (offline signer)**. The wallet disconnects
   and stays offline. If no key is in memory, unlock the vault.
2. On the cold device, export the pairing (QR/file). It contains the first 20
   default BIP-44 addresses and a 4-byte fingerprint.
3. On the online device, switch to **Online (watch-only companion)**. Import
   the pairing and compare the fingerprint on both screens. The first paired
   address becomes the watch-only account.
4. Leaving cold mode locks it. A hot or online session must be explicitly
   unlocked/paired again; keys are not carried across the boundary.

## End-to-end flow

```
online companion                         cold signer (offline)
----------------                         ---------------------
1. build unsigned EIP-1559 request
   (chain, nonce, fees, gas, to,
    value, calldata, asset info)
2. store pending request
3. show QR / file / paste  ───────────▶ 4. import request
                                        5. decode + validate:
                                           version, chain 56/97,
                                           expiry, from is one of
                                           the first 20 addresses,
                                           native/calldata match
                                        6. user reviews recipient,
                                           amount, fee cap, calldata
                                        7. sign with matching
                                           m/44'/60'/0'/0/<index>
                                        8. self-verify the result
                                        9. show signed response
10. import response  ◀──────────────────┘
11. require the exact request still
    pending with identical bytes
12. recompute digest, parse raw tx,
    compare every field, r/s/yParity,
    hash; recover exactly one signer
13. refuse if already broadcast or
    signed after expiry
14. broadcast raw bytes
15. node hash must equal the local
    hash; otherwise report unknown
    outcome and burn the bytes
```

Request lifetime defaults to **30 minutes** and is capped at 24 hours. A
response produced after the request expired (plus 5 minutes of clock skew) is
refused. The online side also refuses a response for a request it no longer
has pending. Keep both devices' clocks reasonably synchronized.

## Protocol envelopes

All three payloads use the same versioned envelope:

```json
{
  "magic": "BNBCOLD",
  "version": 1,
  "kind": "pairing | request | signature",
  "payload": { "...": "..." },
  "checksum": "<sha256 of canonical JSON payload>"
}
```

Rules enforced by [`lib/cold_wallet_protocol.dart`](../lib/cold_wallet_protocol.dart):

- canonical JSON (sorted object keys), SHA-256 checksum;
- exact allow-listed fields; unknown or missing fields are rejected;
- size limits: pairing 8 KiB, request 32 KiB, signature 16 KiB;
- addresses must be valid EIP-55/EIP-20 addresses; duplicates are rejected;
- pairing chain is 56 or 97; request chain is 56 or 97;
- request ids are 8–64 URL-safe characters; expiry must follow creation and
  be at most 24 hours later;
- signed responses carry `requestHash` (the EIP-1559 signing digest) and
  `yParity`; `v` is the full recovery id (0–3), not the legacy 27/28 value;
- native-asset requests carrying calldata are rejected;
- the checksum is an integrity check, **not** an authenticator. Authenticity
  comes from the ECDSA signature over the exact transaction and from the
  paired address fingerprint.

## What is stored where

`ColdWalletService` persists only public data in preferences:

| Key | Content |
|---|---|
| `cold_pairing_v1` | pairing envelope (public addresses, fingerprint) |
| `cold_pending_requests_v1` | unsigned request envelopes, bounded to 20 |
| `cold_signed_responses_v1` | signed response envelopes, bounded to 20 |
| `cold_signed_request_ids_v1` | ids already signed, bounded to 20 |
| `cold_broadcast_hashes_v1` | tx hashes already broadcast, bounded to 20 |

No secrets are written by the cold flow. The vault remains the only place a
seed or private key is persisted, and only in its encrypted envelope.

## Verification before broadcast

The online companion never trusts the cold device's claims. It re-derives:

1. the unsigned payload and `keccak256` digest from the pending request;
2. the parsed raw transaction from the response;
3. every field (chain, nonce, fees, gas limit, recipient, value, calldata,
   access list);
4. `r`, `s`, `yParity`, `v`, and `keccak256(raw)` against the advertised hash;
5. the recovered signer against the paired `from` address.

The independent implementation in
[`verification/verify.cjs`](../verification/verify.cjs) uses **ethers.js
6.17.0** (not web3dart) on a synthetic public test vector. It checks the same
payload/digest/raw bytes/hash/signature/recovered signer and rejects eight
field substitutions. CI runs it on every push.

```sh
cd verification
npm ci
node verify.cjs
```

## Transport channels

- **Display QR** of the envelope text on the sending device.
- **Export to file** (`.json`) through the platform save dialog.
- **Paste** the envelope text or a file path.
- **Camera QR scanning** is not implemented in this Linux build. Use file or
  paste; a phone build would need a camera plugin, which is out of scope here.

QR codes of a full signed transaction can be large. If a QR does not fit,
use the file. The protocol rejects payloads above its size limits rather than
truncating them.

## Failure behavior

| Situation | Behavior |
|---|---|
| Pairing checksum/fingerprint wrong | refuse import; ask for a fresh pairing |
| Request expired | refuse to sign and refuse to verify |
| Request `from` not in first 20 default addresses | refuse to sign |
| Custom derivation path does not match `from` | signer refuses |
| Response bytes differ from pending request | refuse; nothing is broadcast |
| Wrong signer / wrong chain / wrong nonce / substituted field | refuse |
| Replayed request id with different bytes | refuse |
| Already broadcast hash | refuse |
| Node returns a different hash | report unknown outcome; do not resend; bytes burned |
| Cold mode tries to connect | fail closed; no RPC call leaves the device |

## Limits

- The chain registry includes BNB Smart Chain mainnet (56), BNB Smart Chain testnet (97), Ethereum mainnet (1), and Sepolia (11155111). Use only the testnets with this pre-release.
- Only EIP-1559; legacy fee requests are not created for the cold flow.
- Access lists are rejected.
- First 20 default BIP-44 accounts only (`m/44'/60'/0'/0/0..19`). Custom
  derivation paths are not carried in the request.
- No camera QR on Linux.
- No two-physical-device field test has been recorded.
- No third-party audit.

## Network-isolated launcher

Cold mode blocks every app-initiated call at runtime. For a stronger,
OS-enforced boundary, the `.deb` also installs `x-wallet-offline`. It runs the
same binary inside an empty network namespace with only a loopback interface:

```sh
x-wallet-offline
```

It requires `util-linux` and user namespaces. If the namespace cannot be
created, the launcher **fails closed** and tells you to keep the machine
physically offline; it never falls back to a networked run.

For a dedicated cold machine, the stronger procedure is:

1. Use a machine that has no Wi-Fi/Bluetooth hardware enabled and no network
   cable; disable the interfaces in the firmware/OS as well.
2. Boot a clean, fully updated OS from removable media if possible.
3. Run `x-wallet-offline` (or `unshare -n -- x-wallet`) and verify that the
   only interface in the namespace is `lo`.
4. Move signing requests and responses only by USB or by displaying/copying
   the payload, and verify the payload hash on the cold screen before signing.
5. Never connect the cold machine to a network, even briefly, for updates.

## Tests

```sh
flutter test test/cold_tx_codec_test.dart          # 4
flutter test test/cold_wallet_protocol_test.dart   # 15
flutter test test/cold_wallet_service_test.dart    # 15
flutter test test/cold_wallet_test.dart            # 8
cd verification && npm ci && node verify.cjs       # independent ethers
```

See [`docs/TESTING.md`](TESTING.md) for the full matrix and the exact limits
of what these tests do and do not prove.

---

## `docs/TESTING.md`

# Testing and verification guide

This page records how the wallet is tested, what the checks actually prove,
and where the limits are. A green run is **not** a security audit.

## Prerequisites

- Flutter 3.47.6 / Dart 3.13.5 (the versions used for the recorded runs).
- Node.js 24 and npm (for the independent ethers.js check).
- OpenSSL 3 for the TLS pinning integration test.
- Linux for the kernel memory-hardening test (`prctl`/`setrlimit`).
- `anvil`/Foundry is **not required** by the automated suite; no local-chain
  integration test is included (see Limits).

## Commands

```sh
flutter pub get
flutter analyze --no-pub

# Full test driver: all suites run strictly one at a time for reproducibility.
bash scripts/test-suite.sh

# Or run the two phases yourself:
flutter test --exclude-tags kdf --concurrency=1
flutter test --tags kdf --concurrency=1

# One file / one test:
flutter test test/cold_wallet_service_test.dart
flutter test test/workers_test.dart --plain-name 'pinHashJob keeps the exact v1.0.4 record format (64 MiB Argon2id)'

# Independent, non-Dart verification of the cold-signing bytes:
cd verification && npm ci && node verify.cjs && cd ..

# Release hygiene:
bash scripts/secret-scan.sh
python3 scripts/dependency-audit.py
python3 scripts/test_inventory.py --check
python3 scripts/release_manifest.py --check
python3 scripts/generate_docs.py --check
python3 scripts/release-gate.py
```

The production KDF uses the reference native Argon2 library and takes about
**344 ms** for one 64 MiB / t=3 / p=4 derivation on the release-check machine.
The debug pure-Dart fallback is ~110 s; it is not acceptable for a release and
is guarded by `test/kdf_production_test.dart`. Envelope/format suites use an
assert-guarded test KDF so they do not repeat the expensive derivation.

The complete driver is serial: parallel workers made
stateful Flutter/widget suites flaky and overlapping KDF derivations can
exhaust a small release machine. No test is skipped or relaxed.

## Recorded runs (2026-11-03, historical)

> Historical results from an earlier commit. Current candidate results are in
> `docs/GENERATED_STATUS.md` and `docs/TESTING_STRATEGY.md`.

| Suite | Count | Result |
|---|---|---|
| `test/cold_tx_codec_test.dart` | 4 | pass |
| `test/cold_wallet_protocol_test.dart` | 15 | pass |
| `test/cold_wallet_service_test.dart` | 15 | pass |
| `test/cold_wallet_test.dart` | 8 | pass |
| `test/tls_pinning_test.dart` | 6 | pass |
| `test/memory_protection_test.dart` | 2 | pass |
| `test/widget_test.dart` | 3 | pass |
| `test/privacy_dialogs_test.dart` | 2 | pass |
| Full non-KDF suite | 209 | pass |
| KDF suite (`--tags kdf`) | 10 (7 vault + 3 workers) | known crash on this 2-core 4 GB machine after ~2.5 h; individual tests pass when run with generous timeouts; resource exhaustion documented in SECURITY_AUDIT.md |
| `verification/verify.cjs` (ethers.js) | 1 script, 8 substitution cases | pass |
| `scripts/secret-scan.sh` | 1 scan | pass |
| `flutter analyze --no-pub` | — | no errors; warnings/infos recorded below |

The recorded table above is historical evidence, not a claim about the
current working tree. The 2026-11-04 remediation branch was subsequently
checked with `flutter analyze --no-pub`, which completed with **No issues
found**. The complete current-tree test driver has not yet produced a
recorded terminal result; see `SECURITY_AUDIT_2026-11-04.md` for the exact
focused-suite evidence and release blockers.

## What each area proves

### Cold transaction codec

`test/cold_tx_codec_test.dart` pins the exact EIP-1559 payload and digest for
a known public vector, and rejects non-canonical RLP, wrong field lengths and
invalid signature scalars.

`verification/verify.cjs` is the independent oracle. It imports only
ethers.js, parses the raw signed transaction emitted by the Dart codec,
recomputes the payload/digest, checks `r`/`s`/`yParity` and the transaction
hash, recovers the signer, and repeats the digest/recovery check after
changing each of eight signed fields (recipient, value, chain, nonce, gas,
fees and calldata). It does not use web3dart or the Dart codec.

### Cold protocol and service

`test/cold_wallet_protocol_test.dart` covers envelope integrity, expiry,
unknown/missing fields, duplicate addresses, native/calldata mismatch,
checksum tampering and `v`/`yParity` disagreement.

`test/cold_wallet_service_test.dart` covers persistence, bounded storage,
single-use request ids, offline signing, replay with different bytes, a
foreign signer, response verification against a changed request, a response
for a non-pending request, future timestamps, strict broadcast, a mismatched
node hash (bytes burned), and a tampered response that must never reach the
node (the fake RPC records zero broadcasts).

### TLS pinning

`test/tls_pinning_test.dart` generates an ephemeral CA and server certificate
with OpenSSL, verifies that Dart and OpenSSL compute the same SPKI SHA-256
pin, and proves:

- a correct pin succeeds only after standard TLS validation;
- a wrong pin fails even though the chain is trusted;
- a correct pin cannot bypass hostname validation;
- a correct pin cannot bypass CA validation;
- an empty pin list fails closed;
- pinned HTTP CONNECT is refused before any socket is opened.

### Memory hardening

`test/memory_protection_test.dart` reads the actual kernel state of the test
process: `PR_GET_DUMPABLE` is 0 and the core-file soft limit is 0. It does not
prove that every page is locked; `mlockall` is best-effort and may fail under
a low `RLIMIT_MEMLOCK`.

### Widget and dialog tests

`test/widget_test.dart` boots the app with mock preferences and no network.
`test/privacy_dialogs_test.dart` opens the proxy/Tor dialogs and checks the
options and URL parsing. `AppStorage.init()` deliberately skips the OS keyring
under `FLUTTER_TEST`; without that, the test runner's fake-async zone can wait
forever on an unserviced platform channel.

## What is not tested

- **No third-party audit.** The tests are written by the same project that
  wrote the code.
- **No real-chain broadcast.** The broadcast gate is tested with a fake RPC.
  `anvil` is not installed, so no local EVM accepted or rejected a signed
  transaction in this run.
- **No two-device cold transfer.** File/paste/QR display paths are exercised
  in code/tests, not by carrying a file between two physical machines.
- **No camera QR scanning on Linux.**
- **No APK/deb build in this run.** The release keystore is intentionally not
  in the repository; `scripts/build-apk.sh` requires an external keystore.
- **No Windows/macOS run.** The memory-hardening test is Linux-only.
- **No hardware wallet.**

## Interpreting failures

- `TimeoutException ... Test timed out` in a KDF test usually means the
  machine is too slow or another derivation is running. Re-run the KDF phase
  alone with `--concurrency=1`; do not lower the Argon2id parameters to make a
  test pass.
- `Bad state: Cannot close sink while adding stream` from the Flutter test
  runner means the runner was killed mid-test (often by a timeout), not that
  an assertion failed. Read the earlier output for the real cause.
- Any failure in `verification/verify.cjs` means the signed bytes, digest,
  fields or recovered signer drifted. Do not "fix" the fixture without an
  independent reason; investigate the codec first.

