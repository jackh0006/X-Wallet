# X Wallet 2.19.2 custody self-audit

**Candidate:** `25e2024` (branch `security/2.19.2-custody`, based on published
`v2.19.1` / `743ab3b`). **Version:** `2.19.2+53`.

This is an internal self-audit, not an independent audit. The historical
baseline is the 13 December 2026 audit of 2.19.1: **43/100 custody**, 72/100
engineering quality. Points below are awarded only for evidence produced for
this release.

## Issue-by-issue checklist

| # | Finding | Status | Code | Test / evidence | Remaining risk |
|---|---|---|---|---|---|
| 1 | v2 password wrapper alone yielded the DEK | **Fixed** | `lib/vault.dart` v3 `BNBVL005`: KEK = HKDF(Argon2id(password) ‖ HKDF(device)); one wrapped DEK | `vault_test.dart`: round-trip, wrong password, wrong device, v2 fixture migration | Software keys only; Linux device material is a file |
| 2 | Both factors must be cryptographically necessary | **Fixed for vault/metadata** | v3 requires password key and device key to derive the wrapping key | Wrong-factor/missing-factor tests; copied v2 fixture requires both | No hardware-backed key on Linux |
| 3 | Linux device secret is owner-readable, not hardware | **Modeled, not fixed** | `AppStorage`/security narration; high-value mode does not claim hardware | Manual code inspection; `drawer_secret_test` | A copied OS account / live process can still use the key |
| 4 | Portable recovery separate from local vault | **Preserved** | `PortableBackup` `BNBBKP01`, password-only Argon2id + XChaCha20 | `portable_backup_test.dart`, `backup_restore_e2e_test.dart` | Weak backup password is offline-guessable |
| 5 | Inventory of old-envelope uses | **Covered** | account vaults, secondary vaults, device metadata, imports, password change, move | v3 fixture; `vault_management_test`, `multi_vault_test`, `metadata_vault_test` | No live upgrade of a real user vault; only fixtures |
| 6 | Atomic, crash-safe migration | **Implemented** | `.pre-v3.bak` (0600), atomic write, read-back/decrypt/account validation, rollback, leftover-backup cleanup | Code review + v2→v3 fixture; no crash-injection test for this exact path | Power-loss injection not run |
| 7 | Two app instances | **Partially covered** | `withVaultOperationLock` / process locks around vault writes | existing multi-vault/storage tests | Multi-process stress not run |
| 8 | Retire old local copies | **Implemented after verification** | legacy backup shredded only after v3 read-back; interruption leaves recoverable original | migration code | A previously copied legacy file cannot be revoked |
| 9 | Wipe after failed attempts defaults to 10 | **Fixed** | `migrateWipeDefaultV2` sets inherited/missing to 0; opt-in marker | `wipe_opt_in_test.dart` (2) | None for default; explicit opt-in remains destructive |
| 10 | Wipe opt-in without recovery coverage | **Improved** | confirmation lists every saved account and requires acknowledgement; mnemonic quiz is not treated as coverage | settings code; wipe test | UI acknowledgement is not cryptographic proof of a backup |
| 11 | Canceled biometric/empty PIN counted as failure | **Fixed** | empty PIN after canceled biometric returns without `verifyPin` | code inspection; app-lock tests | Physical biometric prompt not tested |
| 12 | Rate limiting durable | **Preserved** | secure-storage backed backoff | existing `security_policy_test`, `audit_regressions_test` | No physical restart drill |
| 13 | Transactional restore | **Partially covered** | existing rollback/import validation; portable import re-encrypts v3 | `vault_management_test`, `backup_restore_e2e_test` | No interrupted-restore fault injection |
| 14 | Reviewed gas limit exact | **Fixed** | `SendIntent.verify` requires `intendedGasLimit` equality | `send_intent_test` changed-gas refusal + positive transfer | Other transaction types still rely on existing flow |
| 15 | Full reviewed intent for swaps/approvals/replacements | **Partial** | existing quote/router/approval checks; new dust-pool USD and 50% impact guards | `swap_test`, `hardening_regressions_test` | No independent per-field immutable intent object for every swap field |
| 16 | Exact-byte retry after uncertain broadcast | **Preserved** | saved signed bytes; Activity retry | `tx_lifecycle_test`, prior release tests | No live network fault drill |
| 17 | Native limit does not protect token balance | **Unchanged / documented** | spending policy covers native amount; token approvals are exact | existing spending tests | No token-unit/cumulative limit; label remains |
| 18 | High-value mode for large balances | **Gated, not complete** | watch-only coordinator requires no hot key, app lock, auto-lock; blocks hot switch; disables reveal | `high_value_mode_test.dart` | No hardware wallet or threshold integration |
| 19 | Hardware/threshold custody | **Not delivered** | none | none | Outside this release; no claim |
| 20 | Android testnet-default ambiguity | **Fixed** | `build-apk.sh` defaults `BNB_TESTNET_ONLY=0`, prints policy | script inspection; APK not rebuilt | Candidate APK not built in this task |
| 21 | XAUT dust-pool absurd quote | **Fixed** | canonical contract/decimals retained; `SwapQuoter` 50% impact cap; UI USD output ≥ 50% input guard | `swap_test` impact guard; canonical contract test | No deep V2 XAUT venue; quote rejects instead of routing to V3 |
| 22 | Local-only test entry | **Preserved** | `test-suite.sh` excludes `test/integration/**` | script inspection; full suite did not enter public network tests | No live chain test in this release |
| 23 | Packaged release | **Linux + Android packages PASS; physical Android not tested** | build from `8863446` | `x-wallet-2.19.2-amd64.deb` sha256 `fedf2d71…c3f06ac1`, owner GPG `CC819EF5…4BCCE06B`, 10 s desktop launch; APKs `c06d2677…` / `df234c54…` | Android/physical device not tested |
| 24 | Independent assurance / track record | **No new credit** | none | none | Self-audit only |

## Evidence commands

```bash
flutter analyze --no-pub
flutter test --no-pub --concurrency=1 \
  test/vault_test.dart test/kdf_production_test.dart \
  test/vault_header_validation_test.dart test/backup_restore_e2e_test.dart \
  test/metadata_vault_test.dart test/multi_vault_test.dart \
  test/wipe_opt_in_test.dart test/high_value_mode_test.dart \
  test/send_intent_test.dart test/swap_test.dart
bash scripts/test-suite.sh
```

Focused result: **111 tests passed** across the crypto, migration, wipe,
high-value, intent and swap files listed above.

Full-suite result: **107/107 files passed, 0 skipped** at code commit
`25e2024c7760d3d0eee4797337e3cf9f21341c72` (85 change-scoped baseline files
reused, 22 rerun after the custody/vault changes). Mutation testing: **7/7 killed (100%)**, including the v3 hostile-header policy.

## What changed in the threat model

- A copied v2 vault plus a password could unwrap the DEK without the device
  factor. A copied v3 vault requires **both** the password and the device
  material.
- The Linux device factor is still an owner-readable file. A compromised OS
  account or live unlocked process can still use it. This release does not
  call that hardware-backed.
- A portable backup remains password-only because disaster recovery must work
  after device loss; it is intentionally not the local vault envelope.
- High-value mode is a **watch-only coordinator**, not threshold custody. One
  compromised online computer cannot sign, but a compromised offline signer
  can. There is no hardware display guarantee in this release.
- Destructive wipe is off by default; an inherited setting is not consent.

## Candidate validation record

- Source release commit: `8863446` (code commit `25e2024`; docs/test-only follow-up).
- Toolchain: Flutter 3.47.6 stable, Dart 3.13.5, Linux x86_64.
- Effective Linux flags: mainnet default; no `XWALLET_TESTNET_ONLY` define.
- Linux package: `x-wallet-2.19.2-amd64.deb`, sha256
  `fedf2d71af2b70cc7d9b16d9413d4b1a8733d3bb7ab8d27a63513ff6c3f06ac1`.
- Signature: owner production key `CC819EF5E109A1518E840379D8C0CEC84BCCE06B`
  (explicitly not the production key).
- Package check: GPG signature verified, SHA256SUMS verified, package version
  2.19.2.
- Launch: `package-launch-smoke.sh` unavailable (no Xvfb on host); extracted
  packaged binary launched on DISPLAY=:0 and stayed alive for the 10-second
  window (`launch_exit=124`).
- Android APKs: production-signed arm64 `c06d2677…` and universal `df234c54…`; signer verified; no physical-device drill.
- Full suite: 107/107 files at `25e2024`; 110-file inventory includes three
  separately-run integration files excluded by `test-suite.sh`.
- Mutation: 7/7 killed.
- Reproducibility: **PASS** using resumable fixed-path builds with
  `SOURCE_DATE_EPOCH=0`, `TZ=UTC`, `LC_ALL=C`, serial CMake, prefix maps and
  `--build-id=none`: A = B = `f1d15f24…866f7`, identical file manifests.
  The host restarted during the monolithic script; the resumable equivalent
  preserved the same fixed path and flags.

## Scorecard (historical baseline 43/100)

| Category | Before | After | Evidence |
|---|---:|---:|---|
| Key storage and access | 6/25 | 10/25 | v3 factor binding, atomic migration; software-only Linux device file |
| Signing and spending controls | 11/20 | 14/20 | exact gas limit, dust/impact guards, high-value gate; full per-field swap intent not delivered |
| Testing and verification | 10/15 | 12/15 | v3 fixture/migration, wipe, gas, high-value, dust quote tests; packaged Android still pending |
| Release integrity | 10/15 | 12/15 | production GPG/Android signatures, reproducible build, evidence pending tag |
| Isolation and recovery | 5/15 | 7/15 | watch-only coordinator gate, portable recovery, atomic migration; no hardware/threshold |
| Independent assurance and track record | 1/10 | 1/10 | no independent audit or live high-value record |
| **Custody total** | **43/100** | **56/100** | production-signed, reproducible release |

Engineering quality: **72/100 historical**, **80/100 provisional** for this
release after full suite, mutation, production packaging and
reproducibility. Custody score remains **56/100** because the device factor is
still software/file based and no hardware/threshold custody is delivered. The increase is from format tests,
migration rollback design, wipe defaults, exact intent checks and the
high-value gate; it is not an independent assurance increase.

## Verdicts

- **Linux software custody:** improved, still not suitable for significant
  funds. A copied app directory alone is inert, but an owner-readable device
  file plus a compromised live OS remains a software boundary.
- **Android software custody:** source-level changes apply; packages built, but no
  physical-device drill was produced here, so no Android verdict is claimed.
- **Independent/offline configuration:** watch-only coordinator mode is gated
  and refuses local signing, but it is software offline signing, not hardware
  or threshold custody. Not high-value ready.

## Remaining release blockers, by potential loss

1. **Crash/power-loss migration drill.** Close with a fault-injection test
   around `.pre-v3.bak`, atomic rename and read-back, plus a real disposable
   vault upgrade. Builder.
2. **Device factor is not hardware-backed on Linux.** Close with OS-keyring or
   hardware-backed key storage and a documented platform matrix; until then do
   not call it hardware binding. Builder + owner platform decision.
3. **No hardware/threshold high-value custody.** Close by integrating and
   physically testing a reviewed hardware signer or deployed threshold wallet.
   Builder + device tester/owner.
4. **Full per-field swap/approval intent.** Close with one immutable reviewed
   intent covering every router/spender/asset/amount/deadline field and
   destructive-change tests. Builder.
5. **No physical Android device test.** Use the production-signed APK from this
   commit and run create/import/sign/lock/export/restore and QR camera drills.
   Builder + device tester.
6. **No independent audit or live high-value record.** External reviewer and
   real operating history; cannot be manufactured by the builder.

## Plain answer

**Would I put significant funds in this exact configuration today? Not yet.**
The v3 vault closes the specific copied-password-wrapper defect and the wipe
default is materially safer, but the Linux device factor is software/file
based, high-value hardware/threshold custody is not delivered, and migration
has not been power-loss drilled. The shortest credible path to “yes” is:
complete the crash-injection migration test, move the device factor to a
hardware-backed keyring, deliver and physically test a hardware/threshold
signer, and obtain independent review.
