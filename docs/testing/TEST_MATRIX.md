# TEST_MATRIX.md — Comprehensive Test Coverage Matrix

**Date**: 2026-11-03
**Baseline Commit**: `68091b06cce3e9c90692e3f632d539ae69734154`

---

## Test Organization

| Category | Tag | Concurrency | Timeout | Purpose |
|----------|-----|-------------|---------|---------|
| **Light Suites** | (none) | 2 | 30s default | Unit, widget, integration (no KDF) |
| **KDF Suites** | `@Tags(['kdf'])` | 1 | 4-15 min | Real 64 MiB Argon2id derivations |

---

## Test Suite Inventory

### Recent storage and transport checks

| Test File | Tests | Tag | Status | Coverage |
|-----------|-------|-----|--------|----------|
| `metadata_vault_test.dart` | 2 | (light) | PASS | Metadata migration, authentication, cleanup and tamper |
| `socks_reply_test.dart` | 1 | (light) | PASS | SOCKS proxy reply address types |
| `session_lock_test.dart` | 6 | (light) | Local PASS | Monotonic idle lock, unlock reset and grace, keyboard activity, background-only |
| `metadata_recovery_test.dart` | 2 | (light) | Local PASS | Settings-only recovery keeps vault files; failure leaves metadata in place |
| `swap_test.dart` | 19 | (light) | Local PASS | V2 ABI, exact-input/output quotes, venue comparison, multi-DEX routers, bounded approvals, DEX signing guard and unlock gate |
| `qr_payload_test.dart` | 8 | (light) | Local PASS | Plain address, EIP-681 chain/value, pay- URI, link query rejection |
| `pattern_lock_test.dart` | 4 | (light) | Local PASS | Pattern validation, canonical drag encoding, short-drag rejection |
| `usd_migration_test.dart` | 4 | (light) | Local PASS | One-time USD/testnet migration, fixed Binance pair parsing |
| `xrp_test.dart` | 7 | (light) | Local PASS | XRP BIP44, passphrase, address/tag and amount parsing |
| `networks_page_test.dart` | 2 | (light) | Local PASS | Network list and global workspace selection |
| `native_key_import_test.dart` | 2 | (light) | Local PASS | 0x hex, bare hex and WIF private-key import validation |
| `native_node_probe_test.dart` | 13 | (light) | Local PASS | Esplora, BlockCypher, kill-switch and XRP server_info node probes |
| `solana_test.dart` | 9 | (light) | Local PASS | Solana derivation, passphrase, raw key, amounts, signed transfer bytes, RPC and kill switch |
| `tron_test.dart` | 11 | (light) | Local PASS | Tron BIP44, addresses, amounts, protobuf TransferContract, signature/recovery, service and kill switch |
| `tron_token_test.dart` | 10 | (light) | Local PASS | TRC20 calldata, metadata, node-built transaction verification, send/broadcast and kill switch |
| `ton_test.dart` | 13 | (light) | Local PASS | TON BIP44, v4R2 address/BOC, signature, amounts, service and kill switch |
| `ton_jetton_test.dart` | 11 | (light) | Local PASS | USDT jetton metadata, wallet derivation, TEP-74 transfer body, service |
| `solana_ata_test.dart` | 8 | (light) | Local PASS | ATA/PDA vectors, on-curve check, createIdempotent+transfer message and fees |
| `xrp_dex_test.dart` | 11 | (light) | Local PASS | TrustSet/OfferCreate/OfferCancel codecs, direct-book quote/slippage, guards and kill switch |
| `solana_swap_test.dart` | 12 | (light) | Local PASS | Jupiter quote validation, v0 versioned signing, signature slots, tamper/fee-payer guards |
| `tron_swap_test.dart` | 9 | (light) | Local PASS | SunSwap selectors, quotes/slippage, exact approve, node tx checks and kill switch |
| `ton_swap_test.dart` | 9 | (light) | Local PASS | DeDust vault/pool verification, native/jetton bodies, BOC vectors, guards |
| `xrp_live_test.dart` | 1 | integration | Local PASS | Live XRPL mainnet account and fee read |
| `xrp_live_send_test.dart` | 1 | integration | Local PASS | Live XRPL testnet sign, submit and validated result |

### Core Cryptography

| Test File | Tests | Tag | Status | Coverage |
|-----------|-------|-----|--------|----------|
| `vault_test.dart` | 10 | `kdf` | ✅ PASS* | Vault v2 round-trip, wrong pw/dev, fresh nonce, downgraded params, no oracle, v1 migration |
| `kdf_production_test.dart` | 3 | `kdf` | ✅ PASS | Fixed production parameters, native vs pure-Dart agreement, one real 64 MiB round-trip |
| `workers_test.dart` | 3 | `kdf` | ✅ PASS* | Worker isolate encrypt/decrypt, wrong device key, pinHashJob format |
| `wallet_core_test.dart` | 12 | (light) | ✅ PASS | Mnemonic, derivation, address, signing, import |

*The suites now use the reference native Argon2 library when available; the
real production path is measured in `kdf_production_test.dart`. Envelope tests
use an assert-guarded test KDF so they prove format/tamper behavior without
paying for repeated 64 MiB derivations.

### Property-Based and Fuzz-Style

| Test File | Tests | Tag | Status | Coverage |
|-----------|-------|-----|--------|----------|
| `fuzz_and_property_test.dart` | 10 | (light) | ✅ PASS | Amount round-trips, checksum invariants, canonical RLP fuzz, vault/envelope fuzz, ERC-20 calldata totality |

### Hardening Regressions (1.5.3)

| Test File | Tests | Tag | Status | Coverage |
|-----------|-------|-----|--------|----------|
| `hardening_regressions_test.dart` | 11 | (light) | ✅ PASS | Pending recovery state, cancel verification, approve spender, unlimited threshold, token spoofing, clipboard guard, cold-mode price gate |
| `multi_vault_test.dart` | 8 | (light) | ✅ PASS | Three vaults, create/switch/rename/delete, password change, pending isolation |
| `portable_backup_test.dart` | 5 | (light) | ✅ PASS | Round-trip, wrong password, tamper, truncation, fresh-device restore |
| `privacy_startup_test.dart` | 2 | (light) | ✅ PASS | Tor transport rebuilt after init, USD prices on by default |
| `node_secret_storage_test.dart` | 3 | (light) | ✅ PASS | Node credentials absent from plain prefs, export strips them, PIN fails closed |
| `audit_regressions_test.dart` | 17 | (light) | Local PASS | BIP-39, EIP-55, PIN backoff, sender binding and cold token validation |
| `erase_all_appstate_test.dart` | 1 | (light) | ✅ PASS | AppState.eraseAll completes without the process-lock deadlock and removes vault/log/drawer |
| `archive_preservation_test.dart` | 5 | sequential | Local PASS | Corrupt and cross-wallet archive preservation, concurrent receipt writes |

### Real EVM Integration (tag: `integration`)

| Test File | Tests | Tag | Status | Coverage |
|-----------|-------|-----|--------|----------|
| `anvil_test.dart` | 3 | `integration` | ✅ PASS | Native transfer, wrong-chain rejection, ERC-20 deploy/mint/transfer/approve/revoke/revert against Anvil chain 97 |

These tests are excluded from the default 47-file suite and run in the
`integration` workflow with a pinned Anvil 1.9.0 node.

### Cold Wallet

| Test File | Tests | Tag | Status | Coverage |
|-----------|-------|-----|--------|----------|
| `cold_tx_codec_test.dart` | 6 | (light) | ✅ PASS | Canonical payload, digest, signed tx parsing, field validation |
| `cold_wallet_protocol_test.dart` | 15 | (light) | ✅ PASS | Pairing/request/signature envelopes, checksums, expiry, substitutions |
| `cold_wallet_service_test.dart` | 23 | (light) | Local PASS | Replay reservations, authorization, migration, signing and broadcast |
| `cold_review_regression_test.dart` | 7 cases | (light) | Local PASS | Pairing, session locking, transfer-from owner, and chain-specific review |
| `cold_wallet_test.dart` | 8 | (light) | ✅ PASS | Existing cold wallet tests |

### Network & Privacy

| Test File | Tests | Tag | Status | Coverage |
|-----------|-------|-----|--------|----------|
| `tls_pinning_test.dart` | 7 | (light) | ✅ PASS | Standard validation + pin, pin cannot bypass CA/hostname, CONNECT refused |
| `privacy_dialogs_test.dart` | 4 | (light) | Local PASS | Proxy/Tor options and external link warnings and cold-mode guard |
| `nodes_test.dart` | 6 | (light) | ✅ PASS | Node book CRUD, enable/disable, reset, test checklist |
| `node_manager_test.dart` | 19 | (light) | ✅ PASS | Pool selection, strict mode, import/export |
| `ua_scrub_test.dart` | 5 | (light) | Local PASS | User-Agent scrub, cold-mode HTTP guard and in-flight cancellation |
| `rpc_adversarial_test.dart` | 7 | (light) | Local PASS | Signing authorization, wrong chain, malformed RPC and URL policy |
| `price_service_test.dart` | 13 | (light) | ✅ PASS | USD conversion, missing price, labels, CoinMarketCap and CoinGecko parsing |

### Transaction & Fees

| Test File | Tests | Tag | Status | Coverage |
|-----------|-------|-----|--------|----------|
| `fee_engine_test.dart` | 12 | (light) | ✅ PASS | Fee math, EIP-1559/legacy, multi-node merge, sanity clamp |
| `fee_parity_test.dart` | 4 | (light) | ✅ PASS | Terminal v1 parity, terminal arithmetic |
| `send_intent_test.dart` | 20 | (light) | ✅ PASS | Send flow validation, rehearsal, signing, broadcast |
| `tx_lifecycle_test.dart` | 27 | (light) | ✅ PASS | Journey stages, pending, receipt, narration |

### Storage & Security

| Test File | Tests | Tag | Status | Coverage |
|-----------|-------|-----|--------|----------|
| `encrypted_log_store_test.dart` | 4 | (light) | Local PASS | Real encrypted log round-trip, empty archive and JSON export |
| `receipt_store_test.dart` | 8 | (light) | ✅ PASS | BNBRCPT1 envelope, encryption, cap, tamper detection |
| `erase_flow_test.dart` | 1 | (light) | ✅ PASS | Crypto-erasure, overwrite, preference wipe |
| `clipboard_guard_test.dart` | 4 | (light) | ✅ PASS | Secret detection (mnemonic, hex key), auto-clear |
| `drawer_secret_test.dart` | 5 | (light) | ✅ PASS | Device key memoization, fallback, migration |
| `memory_protection_test.dart` | 2 | (light) | ✅ PASS | Kernel state: dumpable=0, core limit=0 |
| `backup_restore_e2e_test.dart` | 4 | `kdf` | ✅ PASS | Synthetic create → encrypted backup → wipe → restore; wrong password, tamper, truncation |
| `filesystem_security_test.dart` | See test file | (light) | Historical focused PASS | Linux atomic-write, permissions, no-follow, and race protections |
| `rollback_injection_test.dart` | See test file | `kdf` | Historical focused PASS | Rollback after controlled post-commit verification failure |
| `vault_header_validation_test.dart` | See test file | (light) | Historical focused PASS | Rejects unsafe or malformed vault headers |
| `vault_import_rollback_kdf_test.dart` | See test file | `kdf` | Historical focused PASS | Import and rollback with production KDF parameters |
| `vault_management_test.dart` | See test file | (light) | Historical focused PASS | Vault-management regression cases |
| `vault_rename_test.dart` | See test file | (light) | Historical focused PASS | Rename and replacement safety |

### UI & Navigation

| Test File | Tests | Tag | Status | Coverage |
|-----------|-------|-----|--------|----------|
| `widget_test.dart` | 7 | (light) | ✅ PASS | App launch, home tab, app lock |
| `navigation_flow_test.dart` | 3 | (light) | ✅ PASS | Unlock→send, unlock→wallet, no save dialogs |
| `settings_state_test.dart` | 5 | (light) | Local PASS | Settings state, cold mode, concurrent transitions and node route disclosure |
| `localization_test.dart` | 1 | (light) | ✅ PASS | English is the only supported language |
| `spending_policy_test.dart` | 7 | (light) | Local PASS | Frozen signing, allowlist, native limit and cancellation value |
| `signing_boundary_test.dart` | 11 | (light) | Local PASS | Service-entry enforcement: frozen, limit, allowlist, unreadable allowlist, session, signer mismatch, chain allowlist, hot signer |
| `chain_policy_test.dart` | 5 | (light) | Local PASS | Testnet-only build refuses mainnet/unknown chains and coerces restored preferences |
| `data_boundary_test.dart` | 5 | (light) | ✅ PASS | No telemetry/ads/AI SDK, no network in key modules, single HTTP choke point |
| `password_strength_test.dart` | 5 | (light) | ✅ PASS | Very weak → Very strong scoring; any length is accepted |
| `security_policy_test.dart` | 2 | (light) | ✅ PASS | 6-digit PIN policy, trivial PIN rejection, strong PIN acceptance |
| `vault_multi_wallet_test.dart` | 10 | (test override) | ✅ PASS | Multiple wallets, one vault password, rename, remove, session cache, app-lock preservation and mode-change key drop |
| `default_tokens_test.dart` | 5 | (light) | ✅ PASS | Canonical BSC USDT/USDC contracts and one-time default merge |
| `cold_private_key_test.dart` | 3 | (light) | ✅ PASS | Private-key cold signing, wrong-key refusal, replay safety |
| `legacy_migration_test.dart` | 2 | (light) | ✅ PASS | Legacy app-directory copy, no overwrite, 0600 device secret |
| `public_defaults_test.dart` | 4 | (light) | ✅ PASS | HTTPS public RPC defaults, independent operators, defaults present |
| `token_registry_test.dart` | 3 | (light) | ✅ PASS | Canonical BSC names, BNB · BSC, lookalike unverified warning |
| `create_wallet_dialog_test.dart` | 3 | (light) | ✅ PASS | Creation flow, seed entry, backup quiz |
| `backup_quiz_test.dart` | 5 | (light) | ✅ PASS | 3-word verification, creation + settings |
| `journey_map_test.dart` | 3 | (light) | ✅ PASS | 5-stop map, states, detail |
| `hold_to_confirm_test.dart` | 1 | (light) | ✅ PASS | Hold gesture, cancellation |
| `accessibility_test.dart` | 3 | (light) | ✅ PASS | Semantics label, keyboard hold/early release, 200% text scale |
| `donations_test.dart` | 2 | (light) | ✅ PASS | Addresses match DONATE.md exactly, copy/QR dialog, 14 rows |
| `localization_catalog_test.dart` | See test file | (light) | Historical focused PASS | All maintained localization catalogs provide required text |

### Token & Assets

| Test File | Tests | Tag | Status | Coverage |
|-----------|-------|-----|--------|----------|
| `token_sources_test.dart` | 4 | (light) | ✅ PASS | Official sources, user links, CI checker |
| `watch_only_test.dart` | 2 | (light) | ✅ PASS | Watch-only import, send refusal, persistence |

### Logging & Misc

| Test File | Tests | Tag | Status | Coverage |
|-----------|-------|-----|--------|----------|
| `log_presenter_test.dart` | 3 | (light) | ✅ PASS | Simple/Expert modes, category/level mapping |
| `log_canary_test.dart` | 4 | sequential | Local PASS | Log canary integrity and unreadable-archive preservation |
| `story_test.dart` | 10 | (light) | Local PASS | Narration and accurate route descriptions including invalid proxy and HTTP nodes |
| `privacy_config_test.dart` | 13 | (light) | Local PASS | Proxy/Tor config and cold-transition startup guard |
| `receipt_image_test.dart` | 1 | (light) | ✅ PASS | PNG rendering |

---

## Independent Verification (Non-Flutter)

| Test | Command | Status | Coverage |
|------|---------|--------|----------|
| **Cold-signature ethers.js** | `cd verification && npm ci && node verify.cjs` | ✅ PASS | Payload, digest, fields, r/s/yParity, hash, recovered signer, 8 substitutions |
| **Secret scan** | `bash scripts/secret-scan.sh` | ✅ PASS | No tracked keystores, PEM PKs, old password, inline Android pw, hardcoded keys |
| **Static analysis** | `flutter analyze --no-pub` | ✅ PASS | No errors (1 unused_element warning) |
| **SBOM freshness** | `python3 scripts/sbom.py --out docs/SBOM.json && git diff --exit-code` | ⏳ PENDING | SBOM committed and current |

---

## Test Execution Commands

The CI inventory check requires every `test/*_test.dart` file to appear in
this matrix. Adding a test without adding it here fails the required
`sources-and-sbom` GitHub check.

```bash
# Full sequential-aware suite (as in CI)
bash scripts/test-suite.sh

# Manual phases:
flutter test --exclude-tags kdf --concurrency=2    # 209 tests, ~1.5 min
flutter test --tags kdf --concurrency=1            # 10 tests, ~10+ min (sequential)

# Individual KDF tests (with generous timeouts):
flutter test test/vault_test.dart --plain-name "VaultCipher v2 envelope round-trips" --timeout 8m
flutter test test/vault_test.dart --plain-name "VaultCipher v2 envelope rejects a wrong password" --timeout 8m
flutter test test/vault_test.dart --plain-name "VaultCipher v2 envelope rejects a wrong device secret" --timeout 8m
flutter test test/vault_test.dart --plain-name "VaultCipher v2 envelope unknown plaintexts differ" --timeout 8m
flutter test test/vault_test.dart --plain-name "VaultCipher v2 envelope rejects downgraded Argon2id" --timeout 8m
flutter test test/vault_test.dart --plain-name "VaultCipher v2 envelope does not leak which wrapper failed" --timeout 8m
flutter test test/vault_test.dart --plain-name "VaultCipher v1 migration legacy blobs stay readable" --timeout 8m
flutter test test/workers_test.dart --plain-name "vaultEncryptJob → vaultDecryptJob round-trips" --timeout 8m
flutter test test/workers_test.dart --plain-name "vaultDecryptJob refuses the wrong device key" --timeout 8m
flutter test test/workers_test.dart --plain-name "pinHashJob keeps the exact v1.0.4 record format" --timeout 15m

# Independent verification:
cd verification && npm ci && node verify.cjs

# Security scans:
bash scripts/secret-scan.sh
flutter analyze --no-pub
```

---

## Resource Requirements

| Test Type | RAM | CPU | Time (2-core 4GB) | Notes |
|-----------|-----|-----|-------------------|-------|
| Light suites (209 tests) | ~1 GB | 2 cores | ~90 seconds | Concurrent 2-wide |
| KDF suite (10 tests) | ~3 GB peak | 1 core | ~2.5 hours (OOM) | Sequential; each Argon2id ~1m45s |
| Individual KDF test | ~500 MB | 1 core | 1-3 minutes | With 8-15 min timeout |

---

## Coverage Gaps (Not Tested)

| Area | Gap | Reason |
|------|-----|--------|
| **Two-device cold wallet** | Physical exchange | No second device |
| **Anvil/local chain integration** | Real broadcast test | `anvil` not installed |
| **Linux QR camera** | Camera scanning | Plugin not integrated |
| **Atomic vault write (crash sim)** | Power loss during rename | Manual only |
| **Backup/restore** | Encrypted export/import | Manual only |
| **Android build** | APK creation | Requires external keystore |
| **.deb install** | Clean VM test | VM access needed |
| **Reproducible build** | Two-build comparison | Toolchain not pinned |
| **Network leak (packet capture)** | Wireshark/tcpdump verification | Controlled infra needed |

---

## CI Pipeline (`.github/workflows/verify.yml`)

```yaml
jobs:
  secret-scan:     # scripts/secret-scan.sh
  flutter:         # analyze + test-suite.sh
  cold-signature:  # verification/verify.cjs (ethers.js)
  sources-and-sbom: # check_token_sources.py + sbom.py + git diff SBOM
```

All jobs must pass for merge.

---

## Evidence Collection

| Evidence | Location | Generated By |
|----------|----------|--------------|
| Test logs | `docs/evidence/test-results-<date>.log` | `scripts/test-suite.sh` redirect |
| Build logs | `docs/evidence/build-<date>.log` | `scripts/build-deb.sh` / `build-apk.sh` |
| Secret scan | `docs/evidence/secret-scan-<date>.log` | `scripts/secret-scan.sh` |
| Analyzer | `docs/evidence/analyze-<date>.log` | `flutter analyze --no-pub` |
| Packet captures | `docs/evidence/pcap-<date>.pcapng` | Manual (Wireshark/tcpdump) |
| SBOM | `docs/SBOM.json` | `scripts/sbom.py` |

---

*This matrix is updated at every test run. Green = automated test passes; Yellow = implemented but not auto-tested; Red = not implemented.*
| `chains_test.dart` | 8 | (light) | ✅ PASS | BNB/Ethereum chain IDs, native symbols, default tokens, explorer-key isolation |
| `explorer_history_test.dart` | 4 | (light) | ✅ PASS | Etherscan v2 / BscScan host, chain ID and per-chain key isolation |
| `price_provider_test.dart` | 8 | (light) | ✅ PASS | Pinned provider is the only call; no silent fallback; auto order |
| `ethereum_signing_test.dart` | 3 | (light) | ✅ PASS | Official EIP-155 vector; Sepolia binding; cold chain-1 signing |
| `network_kill_switch_test.dart` | 4 | (light) | ✅ PASS | RPC, explorer and price requests blocked before any socket |
| `network_badge_test.dart` | 1 | (light) | ✅ PASS | MAINNET, TESTNET and CUSTOM labels are textual, not colour-only |
| `utxo_wallet_test.dart` | 14 | (light) | ✅ PASS | BIP44/49/84/86 official vectors; LTC/DOGE addresses; WIF round-trip; all four address types from one imported key |
| `utxo_transaction_test.dart` | 9 | (light) | ✅ PASS | BTC/LTC/DOGE build/sign; fee/change; wrong-network refusal |
| `utxo_service_test.dart` | 9 | (light) | ✅ PASS | Esplora/BlockCypher UTXO, fee, broadcast; kill switch |
| `utxo_page_test.dart` | 3 | (light) | ✅ PASS | UTXO screen warning states and TESTNET label |
| `utxo_chain_config_test.dart` | 5 | (light) | ✅ PASS | BTC/LTC/DOGE genesis, magic, port, PoW and network isolation |
| `high_value_mode_test.dart` | 2 | (light) | ✅ PASS | High-value coordinator refuses a hot wallet, requires watch-only/no-key, blocks hot switch |
| `wipe_opt_in_test.dart` | 2 | (light) | ✅ PASS | Inherited 10-failure wipe migrates off; explicit opt-in survives and is required |
