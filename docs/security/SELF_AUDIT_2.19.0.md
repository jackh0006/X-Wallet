# X Wallet 2.19.0 — internal self-audit

**Scope:** Linux amd64 package and Android ARM APKs built from source commit
`e04999f6b9d7a8167d8e3428df53342e5748ef35` (version `2.19.0+51`).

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

## Key and secret boundary

- Wallet seeds and private keys are created and used only in the local app
  process. They are never sent through the RPC, price, explorer or QR paths.
- The vault uses Argon2id (64 MiB, t=3, p=4) + XChaCha20-Poly1305 with
  password and device-bound wrappers. Activity logs, receipts and metadata are
  encrypted at rest.
- The release signing key and Android keystore are owner-controlled and outside
  the repository. Their passphrases were supplied through owner files/env; the
  values were not printed or committed.
- The QR scanner only receives a local MethodChannel result; it has no cloud
  decode path.
- `secret-scan`, `data_boundary_test`, `signing_boundary_test`,
  `clipboard_guard_test`, `log_canary_test` and `archive_preservation_test`
  are part of the recorded test set.

What this does **not** prove: a compromised OS, a rooted phone, a same-UID
attacker while the app is unlocked, memory erasure in a managed runtime, or the
absence of unknown defects.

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

The 105-file suite was completed as a change-scoped run after removing one
duplicate BSC fallback URL: 81 unchanged-input files were reused from the
baseline run at `eacd03f` (the only source delta is the duplicate removal) and
all chain/network/UI tests plus the previously unfinished files were rerun at
`e04999f6`. The release evidence records the actual command and per-file
resume log.

## Known limitations

- No independent security audit.
- No physical Android device runtime/camera test in this environment.
- No live large-value transaction or Tor packet capture.
- A 3×3 pattern has less entropy than a long password; it is convenience, not
  hardware-backed key isolation.
- Public cleartext HTTP RPC is vulnerable to a network-path attacker.
- WebSocket JSON-RPC is not implemented.
- The release is not a substitute for an external audit, hardware wallet or
  air-gapped signing process for large funds.
