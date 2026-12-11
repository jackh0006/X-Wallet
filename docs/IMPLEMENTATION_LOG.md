# Implementation Log

> **Historical document.** This records an earlier version or assessment.
> The current self-audited candidate is testnet-only. Use newly created test
> keys and testnet assets only. Current behavior and open findings are in the
> [candidate release notes](releases/1.6.1.md).


## 2026-12-11 — 2.17.1 local test package

Built the Linux bundle with one build job, created an unsigned local test
package, verified its SHA-256, installed version 2.17.1 locally and started
the application process. It is not a release-verified package. Real-network
pricing, swaps and Tor routes, feature parity and clean-install evidence
remain outstanding. The 102-file full suite passed before the subsequent
native token price changes; focused tests and analysis passed afterward.

## 2026-12-11 — follow-up (working tree, base 51f5fc3)

Added native Home request logs and shortcuts to existing native-chain swap
screens, exposed XRP loading/retry status, and corrected the imported-key
wallet guard. USD enabling requests prices immediately, and a forced refresh
requested during a prior fetch is retried. Prices refresh every five minutes
while the unlocked wallet is foregrounded and USD display is enabled. Restored
the original gold theme.
The focused price, native probe and Settings tests passed locally after the
sandbox prevented Flutter from opening its test socket. These are internal
working-tree checks, not release evidence. Chain parity, real-network flows,
privacy verification and the release gate remain incomplete. The installed
2.17.0 package predates this follow-up. The sequential full suite completed
with exit 0: 102 files passed, none failed or skipped, on the working tree
based on 51f5fc3. `flutter analyze --no-pub` exited 0 after that run. These
internal results are not clean-commit release evidence. After that run, the
working tree added USD values for known Solana, Tron and TON tokens, guarded
by their canonical identity and decimals. The price identity test and Solana, Tron and TON focused tests passed, followed by
`flutter analyze --no-pub` (exit 0). The full suite does not cover this later
state. The dependency advisory audit reported no pub.dev advisory flags.

## 2026-12-11 — price fallback and UI work in progress

Based on `51f5fc3`, the working tree adds per-asset automatic price fallback,
handles provider exceptions, removes assumed stablecoin prices, and rejects
in-flight prices after a kill-switch change. Native node probe validation now
checks exact loopback hosts and offers an opt-in repeating latency test. It starts a violet theme update and aligns the
Pay/Receive form ordering on Solana, Tron and TON.
A complete chain-by-chain interface and privacy review, release checks, and a
independent end-to-end testing remain outstanding. A local unsigned 2.17.0 test package was built and installed; it is not release verified. Automated results are local and not a release
attestation; no independent security audit is implied.


## 2026-11-28 — unreleased cold-chain correction (in progress)

Base commit: `338797b`. Cold signing review and broadcast records used BSC
labels for Ethereum. The working tree uses the registered chain's name, symbol
and storage key. Passphrase whitespace is preserved, cold pairing and signing
derive addresses with the entered passphrase, and long reviews can scroll.
The new UI regression tests passed locally for pairing and signing review on
all four chains. Further checks reject concealed native value, absent or
mismatched token contracts and non-canonical ABI address padding; transfer-from
reviews show the owner and unknown token amounts use base units. The full
default suite passed 73 files (`/tmp/x-wallet-audit-suite-v4.log`, exit 0,
904 s), and local Anvil passed three cases. This is not release evidence:
results are not bound to a final commit or artifact. Pending-record regression
coverage and physical-device testing remain. See
`docs/security/SELF_AUDIT_2026-11-28.md` for open privacy and replay risks.

### Replay reservation follow-up

On branch `audit/cold-review-hardening` after commit `4973580`, request IDs are
reserved before cold signing in a bounded fail-closed registry. The focused
`cold_wallet_service_test.dart` run passed 19 cases, including response
eviction, concurrent conflicting requests, old retained IDs and full/corrupt
registry refusal. This does not establish multi-process or power-loss safety.
The post-send and receipt explorer actions share an explicit external-browser
privacy warning; the warning and receipt tests passed locally. A grouped
navigation run without the required `umask 077` failed two cases; rerunning
the navigation file in isolation with that mask passed three cases.

### Archive preservation follow-up

Unreadable or cross-wallet receipt and activity archives are no longer replaced
with empty archives. Receipt mutations now serialize and check the existing
archive before writing. A failed receipt save leaves the pending transaction in
place and warns the user. Four archive-preservation cases passed locally;
separate multi-wallet archives and visible activity-log failure reporting are
still needed. See the self-audit for limitations.

### Signing-session follow-up

Cold review now invalidates a signing attempt if the wallet session, mode,
network or spending policy changes; the service checks again after reserving
the ID. Hot signing checks before and after RPC connection. Tests cover cold
lock/unlock during review and a revoked RPC signing callback. A cancellation
uses zero native value when evaluated against the spending limit. Direct hot
send and replacement UI tests for lock races remain outstanding.

### Cold-mode network follow-up

The privacy-route test is refused in cold mode. Global and per-node HTTP
clients check an in-process transition flag and persisted mode before new
requests and are closed on entry. Loopback tests observed cancellation of
global and per-node in-flight HTTP requests. External network-link buttons are
blocked, and entering cold mode requests that wallet-managed Tor stop. Data
already sent, other processes, and a Tor process starting concurrently are
not proven isolated; use an OS-level air gap. The route report also discloses
node-specific overrides, warns before a direct override, and no longer
describes HTTP or unavailable configuration as secure. On 2026-11-29, static
analysis and 52 focused privacy, network and settings tests passed locally on
the working tree; these are not independent evidence.
The Anvil fixture now initializes settings and permits a real local HTTP
connection; the wrong-chain case also checks the returned chain ID and reason.
All three local Anvil cases passed after this correction. The full-suite run
for 737dd1f was interrupted and is not a passing result.
The full suite for 0a32dea executed 74 files: 73 passed and the Home widget
test failed because it still expected the superseded route wording. Its
expectation now checks the accurate HTTPS-in-transit description.

### Receipt retention follow-up

Receipt encoding no longer evicts entries beyond 200. Storage refuses an
encoded archive larger than its 5 MiB read limit before the atomic write;
the existing archive remains intact. Local receipt and archive-preservation
tests passed, including 225 receipts and an oversized-write regression. A
bounded archive is not indefinite history, and previously evicted entries
cannot be restored.

### Replacement broadcast recovery

Replacement and cancel flows now save exact signed bytes before broadcast and
recheck authorization after saving. Mismatched hashes and errors retain an
unknown outcome instead of claiming that nothing was sent. Ordinary sends
also retain uncertain outcomes on node errors. SharedPreferences returning
false for a pending-record write now stops the operation. Focused lifecycle,
policy and RPC tests passed (39 tests); widget-level replacement and crash
durability tests remain outstanding.

### Source-only evidence

The complete local suite for e9b9349 passed all 74 files. Nine current-source
checks, including that suite, were recorded with command, commit and log hash.
The source-only bundle preserves the historical release bundle and cannot
supply artifact or release checks. Its validator rejects incomplete, duplicate,
wrong-commit and malformed records. The records are internal self-attestations,
not an independent audit or artifact verification.

Chronological, evidence-bound record. Do not rewrite history here; append new
entries and mark superseded claims.

## 2026-11-06 — release/1.0.10 candidate

**Code commit:** `e474b8956a68febf44ef780c7decf898e9050018`
**Final candidate HEAD:** `142929315b7df572ffae93cbc5ab1a2ec2395724`
**PR:** <https://github.com/jackh0006/X-Wallet/pull/10>

### Cryptography and transaction fixes

- Wired the reference native Argon2id library into `lib/kdf.dart`, with an
  explicit pure-Dart fallback. Measured 344 ms for 64 MiB / t=3 / p=4.
- Added `test/kdf_production_test.dart`: fixed parameters, native vs pure-Dart
  agreement at 1 MiB, one real 64 MiB round-trip under a 60 s guard.
- Envelope/format tests use `VaultCipher.debugKdfOverride` (assert-guarded,
  compiled out of release).
- Fixed `SendIntent.decodeErc20Transfer` to require exact 4+32+32-byte
  calldata; added a trailing-byte regression test.

### Test stability

- Navigation fixture is offline and awaits real storage I/O through
  `runAsync`; HomePage no longer starts real RPC timeouts.
- Storage teardown flushes encrypted-log appends and retries `ENOTEMPTY`.
- Full suite: 47 files / 299 declarations, 47/47 passed locally in 577 s.
- Hosted CI: full suite passes in both push and PR runs.

### Evidence and CI

- Added `release/manifest.json`, `docs/testing/test-inventory.json`,
  `docs/GENERATED_STATUS.md`, generated README status block,
  `scripts/release-gate.py`, `scripts/record_check.py`, `scripts/test_inventory.py`,
  `scripts/release_manifest.py`, and `scripts/generate_docs.py`.
- Added workflows: `dependency-review`, `docs-sync`, `release-build`
  (provenance + SBOM attestations), `reproducibility`, `scheduled-security`.
- Branch protection now also requires `generated-files` and `review`.

### Android incident

- Recorded the historical `scripts/release.keystore` exposure in
  `docs/security/INCIDENT_2026-11-KEYSTORE.md`.
- Added `scripts/verify-android-signer.sh` and
  `release/android-signer-denylist.txt`.
- `scripts/build-apk.sh` requires owner approval, an approved signer, and a
  populated denylist; Android remains blocked.

### Reproducibility investigation

- Two worktrees at different paths differed in `bnb_wallet_gui`,
  `libapp.so`, and three plugin `.so` files.
- `strings` showed `libapp.so` embeds
  `file:///<path>/.dart_tool/flutter_build/dart_plugin_registrant.dart`, and
  plugins embed `<path>/linux/flutter/ephemeral`.
- `readelf -n` confirmed different linker build IDs.
- Rebuilding twice in the same path was identical except one stale
  `native_assets.json`.
- Two clean builds at the same fixed path `/tmp/bnb-repro-final` produced
  identical files and, with `SOURCE_DATE_EPOCH=0` and `gzip -n`, identical
  archives: `134e6b064dcc22b57a23136031b3224b6594af2f9efeb2ad388dfc3b2e6c86d4`.
- Constraint documented: different absolute build paths are not guaranteed to
  match; independent-machine proof is still required.

### Artifact

- Built the unsigned 1.0.10 package from the final docs state.
- SHA-256: `d25ecdb2de3a8e706950158639d0366dc147f339957500a98b3f429c6b549244`.
- `dpkg-deb -x` + `ldd` resolve all libraries; no secret-bearing filenames.
- Not signed, not installed, not published.

### Continuation — durable records and reproducibility fix

- Added `IMPLEMENTATION_STATUS.md`, `docs/IMPLEMENTATION_LOG.md`,
  `docs/SECURITY_SCORECARD.md`, `docs/SECURITY_RISK_REGISTER.md`,
  `docs/TEST_RESULTS.md`, `docs/RELEASE_PROCESS.md`,
  `docs/RELEASE_VERIFICATION.md`, `docs/COMPATIBILITY.md`,
  `docs/BACKUP_AND_RECOVERY.md`, `docs/INCIDENT_RESPONSE.md`,
  `docs/CRYPTOGRAPHY.md`, `docs/TRANSACTION_SECURITY.md`,
  `docs/SUPPLY_CHAIN_SECURITY.md`, and `docs/SECURITY_AUDIT.md`.
- Added `docs/evidence/2026-11-06/` with environment, CI checks, suite summary,
  reproducibility log, same-path diff, and package hash.
- Reworked `scripts/reproducibility-check.sh` to use a fixed absolute build
  path, `SOURCE_DATE_EPOCH=0`, and `gzip -n`.
- Reproducibility result: PASS at `/tmp/bnb-repro-final`, archive
  `388f94bf…`; different absolute paths still differ.
- Provisional self-assessed score: **73/100**, with release blockers listed.
- Added the three-pass self-audit (`docs/SELF_AUDIT_2026-11-06.md`) and an
  independent-review guide (`docs/INDEPENDENT_REVIEW_GUIDE.md`).

## Superseded claims

- “Reproducibility FAILED” (earlier 2026-11-06 entry) is superseded by the
  fixed-path pass above. Different-path builds still differ; the earlier
  failure was real and is retained as investigation history.

## 2026-11-06 — final engineering tranche

- **Release identity:** `scripts/check_release_identity.py` plus 12 negative
  tests; fail-closed on missing checks, stale hashes, malformed commits,
  duplicate checks, missing identity notes, and artifact hash mismatch.
- **Real EVM:** Anvil 1.9.0 chain 97 integration suite. Native transfer,
  wrong-chain rejection, ERC-20 deploy/mint/transfer/approve/revoke/revert,
  signed-field verification. Pinned fixture at
  `test/integration/fixtures/test_token.json`.
- **Mutation testing:** `scripts/security_mutation_check.py`; first run found
  missing zero-address and low-s regressions, both added; final score 5/5.
- **Backup/restore E2E:** synthetic create → encrypted backup → wipe → restore,
  wrong password, tamper and truncation tests.
- **Signing tooling:** owner-only `scripts/sign-release.sh`,
  `scripts/verify-release-signature.sh`, disposable-key negative tests.
- **Android inventory:** `scripts/inventory-android-signers.sh` prints public
  fingerprints only; synthetic-keystore test; incident remains blocked.
- **CI:** Anvil, signing, inventory, mutation, identity, package-smoke,
  two-runner reproducibility and startup/RSS workflows.
- Current scorecard: **79/100**, unsigned and unsigned-for-release.

## 2026-11-12 — X Wallet 1.5.5 release

- **Version:** `1.5.5+17`; release tag `v1.5.5` at
  `cd2f8e69b88a9ab8cd86da985b4d091621458652`.
- **Tested code:** `32b0aad3c296b52e2bfd4d84929c09de5c67eb0d`, preserved by the
  signed tag `tested-1.5.5`; tooling commit `95e34ed` adds passphrase-aware
  release scripts.
- **Squash merge:** `e59124eee13c06d4d79b242396caccc79f43f2a5` from reviewed
  branch head `2b1d192`; evidence PR merged as `cd2f8e6`.
- **Security changes:** reviewed nonce and sender are bound to the exact signed
  transaction; cold-pairing fingerprint covers the chain and every paired
  address; erase-all includes pre-1.2 data directories; Android imports are
  capped at 8 MiB; custom RPC headers reject cookies/referer/origin/
  authorization/API keys/host/framing headers/CRLF/oversized values.
- **Release tooling:** `release-gate.py --require-source` is used by CI;
  `release-verify.yml` downloads the published assets, imports the committed
  public key, verifies `SHA256SUMS`/GPG and the APK signer, then runs
  `--require-verified --artifacts-dir`.
- **Checks:** formatting/analyze PASS; fast suite PASS (68 non-integration
  files); inventory 69 files / 395 declarations; audit regressions 12/12; cold
  oracle PASS; secret/dependency/licence/SBOM PASS; `.deb` build + GPG PASS;
  Android arm64/universal signed with `2a96a384…3ba9a`; package-smoke run
  `43103453990` PASS; fixed-path reproducibility PASS
  (`440aff80…8e08`).
- **Artifacts:** `.deb` `2f8ef873…c77298`; arm64 APK `6978de80…7a16`;
  universal APK `eb6772b3…c186b`; source archive `891b7b41…48436`; SBOM
  `1e9946ed…672a14`; signed `SHA256SUMS` `b7d46b85…2015f`.
- **Status:** `RELEASE APPROVED` for the recorded internal checks. Independent
  audit, independent-machine rebuild, physical Android run, two-device cold
  signing and screen-reader session remain **NOT PERFORMED**. The first
  post-release verifier runs exposed tooling-only bugs; the fixed verifier was
  merged in `4ec8cad`/`eb73927` and re-run against the published assets.

## 2026-11-13 — X Wallet 1.6.0 release

- **Version:** `1.6.0+18`; release tag `v1.6.0` at
  `881e6b62c530ee7565fff947009d663cada5e596`.
- **Tested code:** `5ff0f0a1cc1bd315d80ba55ade4ee0b92dc0720c`, preserved by the
  signed tag `tested-1.6.0`; squash merge `2cdbec7`.
- **New chains:** Ethereum mainnet (1) and Sepolia (11155111) on the shared EVM
  engine.
- **Ethereum defaults:** USDT, USDC and XAUT (Tether Gold) with canonical
  contracts and 6 decimals.
- **Critical self-audit fix:** the selected RPC was stored once globally and
  could be loaded as the Ethereum node after a restart. Node choice is now
  stored as `rpc_<network>`; a BNB node cannot cross chains (SA-10).
- **Per-chain explorer keys:** BscScan and Etherscan keys are isolated and
  migrated from the legacy single BscScan key only for BNB mainnet.
- **Price providers:** automatic, CoinMarketCap, CoinGecko or Binance; optional
  secure API keys; a pinned provider never silently falls back.
- **Cold signing:** every registered chain is accepted; EIP-155 official vector
  and cold chain-1 binding tests pass.
- **Checks:** analysis PASS; fast suite PASS (72 non-integration files);
  inventory 73 files / 415 declarations; 13 new tests; package smoke run
  `43139440335`; reproducibility `fcdf38ad…bc0d`; post-release verifier run
  `43143272091` PASS including APK signer.
- **Artifacts:** `.deb` `b55d1f03…688ef`; arm64 APK `35fd8243…1156`;
  universal APK `cd55737c…0628`; source archive `cd09963a…71c9`; SBOM
  `b561c668…533d`; signed `SHA256SUMS` `95ab87e6…db83`.
- **Historical status:** the earlier assessment allowed small amounts. The current candidate is testnet-only. Independent audit,
  independent rebuild, live Ethereum node run, physical Android, two-device
  cold signing, screen-reader session, hardware wallet and multisig remain
  **NOT PERFORMED / NOT IMPLEMENTED**.

## 2026-11-30 — X Wallet 1.6.2+20 candidate (signing boundary + chain allowlist)

- **Version:** `1.6.2+20`; branch `audit/cold-review-hardening`; the exact
  commit is recorded in `release/evidence.json` and `docs/releases/1.6.2.md`.
- **Signing boundary (finding F2, partially closed):** a single
  `SigningAuthority` now gates hot signing, dust signing, cold offline signing
  and cold companion broadcast. It requires a live session registered by
  `AppState`, the matching signer address, the compiled chain allowlist and the
  spending policy read from storage at signing time. The caller callback can
  only revoke.
- **Fail-closed details:** no session means no signature; a corrupt stored
  allowlist is treated as frozen; an unreadable policy refuses instead of
  allowing.
- **Chain allowlist (F4 scope):** `ChainPolicy` refuses mainnet at network
  selection, RPC selection, pairing import, request creation, signing and
  broadcast. A restored `network` preference is coerced to its testnet
  sibling and a restored mainnet pairing is dropped. Release packages compile
  the restriction with `--dart-define=XWALLET_TESTNET_ONLY=true`.
- **Tests:** `test/signing_boundary_test.dart` (11) and
  `test/chain_policy_test.dart` (5) enter through the services directly; a
  frozen-policy broadcast refusal was added to
  `test/cold_wallet_service_test.dart`.
- **Score:** internal 63/100 unchanged. No independent audit, physical
  device run, independent rebuild or signed artifact exists for this
  candidate.
- **Not implemented:** token-unit and cumulative spend limits, review
  invalidation on policy change, hardware wallets, Android signing.

## 2026-12-08 — X Wallet 2.0.1+21 development build (owner taste build)

- **Base:** `v2.0.0-rc.2` with the 1.6.1/1.6.2 security hardening merged in.
  The merge resolves the 1.6.2 signing authority, encrypted metadata, SOCKS5
  reply validation, cold-mode network gate, archive preservation and
  replacement/cancellation broadcast work against the 2.0 multi-chain tree.
- **Unlock/lock fix:** the idle policy is monotonic, keyboard input counts as
  activity, a fresh unlock resets the clock and gets a five-second grace, and
  the default auto-lock is five minutes. Locking on a real background
  transition still clears signing keys.
- **Fewer unsolicited requests:** startup no longer opens an RPC socket, hidden
  tabs are not built, page refreshes are gated on wallet-data changes, and
  price lookups are not sent on resume. `Show USD` remains opt-in.
- **Same password, one prompt:** the app password and vault password can match.
  A successful app unlock tries the active vault once; a different vault
  password is requested only when the user opens that vault.
- **Recovery:** a forgotten app password can reset local settings without
  deleting wallet vault files, receipts, logs or the device key. The vault
  registry recovers `.bnb` files from the `vaults/` directory.
- **Storage permissions:** a 0755 application-data directory is repaired to
  0700 before use, after the symlink check; the packaged launcher sets
  `umask 077`.
- **Verification (local, uncommitted artifact):** format 166 files/0 changed;
  analyze no issues; fast suite PASS 87 files; `session_lock_test` 6/6;
  `metadata_recovery_test` 2/2; `multi_vault_test` 8/8; ethers.js cold oracle
  PASS with 8 substitutions rejected; npm audit 0 vulnerabilities; secret,
  dependency and licence scripts PASS.
- **Not done by owner instruction:** Android APKs, signatures/tags, evidence
  bundle and release-gate status, upload/push. No independent audit or physical
  device run was performed.

- **Linux blank-window fix:** the release build used Flutter's Impeller
  OpenGLES renderer and showed a blank first-run window on this desktop. The
  Linux runner now calls `fl_dart_project_set_enable_impeller(project, FALSE)`
  before creating the view, and the rebuilt package renders the first-run
  password dialog. Signed `.deb` `1e44b368…e7a4`; owner GPG signature and
  `SHA256SUMS.asc` verify.

## 2026-12-08 — X Wallet 2.1.0+22 (on-chain DEX swaps)

- **Swap page:** exact-input swaps on BNB Smart Chain and Ethereum mainnet.
  Quotes are read directly from reviewed V2 routers (PancakeSwap, BakerySwap,
  BiSwap on BSC; Uniswap, SushiSwap on Ethereum); the best output is chosen
  locally. No remote aggregator API receives the address.
- **Approvals:** exact amount only, never unlimited; USDT-style zero reset.
  The spender is the reviewed router and is checked by the signing boundary.
- **Safety:** on-chain simulation, gas estimate with 20% buffer, reviewed
  minimum received, slippage choices, price-impact warnings, hold-to-confirm,
  pending-record persistence before broadcast, encrypted local receipt.
- **Scope limits:** V2 only; no V3/aggregator/cross-chain/limit orders; token
  unit and cumulative limits are not enforced; swap reverts still cost gas.
- **Tests:** `test/swap_test.dart` covers router pinning, V2 ABI, exact
  approvals, the DEX signing guard and the swap page gate. Full suite result
  is recorded in `docs/releases/2.1.0.md` (full fast suite PASS, 88 files).
- **Artifact:** signed `.deb` `f7967042…88a5b3`; owner GPG signatures on the
  deb and `SHA256SUMS` verify. Installed over 2.0.1 and launched; the
  first-run screen rendered dark gold, not blank.

## 2026-12-08 — X Wallet 2.2.0+23 (native XRP wallet)

- **XRP core:** BIP44 coin 144, secp256k1, classic/X-addresses, optional BIP39
  passphrase (session-only), mainnet/testnet, account sequence, base/owner
  reserve and drops. Official XRP mark ships locally.
- **XRP service:** xrpl_dart 7.6.0 over the wallet's privacy transport;
  account_info, fee, server_state, account_tx, Payment autofill, local signing,
  submit and validated-ledger polling.
- **XRP UI:** balance/reserve, receive QR/copy, destination address/tag, amount,
  reserve-aware Max, review, hold-to-confirm, history and last hash.
- **Live evidence:** XRPL mainnet account/fee read PASS; XRPL testnet payment
  signed, submitted and validated PASS. Mainnet send has not been performed.
- **Not included:** XRPL DEX/trust lines/issued assets, XRP NFTs, SOL, TRX,
  TON/Gram and cross-chain swaps. No placeholder buttons for them.
- **Scope:** XRP is derived from the recovery phrase; raw-key-only wallets
  cannot use it, same as the existing BTC/LTC/DOGE page.
- **Artifact:** signed `.deb` `87c9a93d…37e30`; installed over 2.1.0 and
  launched. The dark first-run screen rendered and the XRP page/asset shipped.

## 2.3.0 — unified network picker

- **Scope:** one Settings → Networks page for EVM, Bitcoin, Litecoin,
  Dogecoin and XRP mainnet/testnet. Wallet cards and local network switches
  removed. Solana, Tron and TON/Gram remain visibly planned only.
- **Verification:** fast suite PASS — 90 files; analyzer/format clean;
  branding, free-use, inventory, evidence, secret, dependency and licence
  gates PASS.
- **Artifact:** signed `.deb` `775e8876…e3104a`; installed over 2.2.0 and
  launched. The installed binary contains the Networks page strings.
- **Still missing:** Solana, Tron and TON/Gram wallets; XRPL DEX; swaps for
  UTXO chains.

## 2.4.0 — one workspace for every implemented network

- **Scope:** global network context drives Home, Wallet, Send, Activity,
  nodes and fees. UTXO and XRP are embedded per tab instead of pushed as
  separate pages. Native history and HTTPS-only endpoint overrides added.
- **Keys:** one BIP39 phrase derives every network; raw secp256k1 wallets
  (0x hex, bare hex, BTC/LTC/DOGE WIF) work on EVM, all four UTXO address
  types and XRP.
- **Privacy:** native requests use the same Tor/proxy client, cold-mode block
  and kill switch; XRP enforces the kill switch in its RPC bridge. Native
  pages clear accounts on lock/session change. No polling.
- **Verification:** fast suite PASS — 91 files; analyzer/format clean;
  branding, free-use, inventory, evidence, secret, dependency and licence
  gates PASS.
- **Artifact:** signed `.deb` `36c93ee3…e881941e`; installed over 2.3.0 and
  launched. The installed binary contains the global-workspace, native
  private-key and network-picker strings.
- **Still missing:** Solana, Tron and TON/Gram wallets; XRPL DEX; swaps for
  UTXO chains; native token registries.

## 2.4.1 — native action fixes and Home vault entry

- **Fixed:** the UTXO Wallet overview Send button now switches to the Send tab
  instead of targeting an unmounted form (reported on DOGE). XRP hero Send does
  the same.
- **Home:** Vault & wallets card can create another vault, switch/unlock a
  vault, add a wallet and jump to Wallet management.
- **Verification:** fast suite PASS — 91 files; analyzer/format clean.
- **Artifact:** signed `.deb` `f3aabaac…a83d0`; installed over 2.4.1 and
  launched. The installed binary contains the Saved wallets, native history and
  Private key backup strings.
- **Artifact:** signed `.deb` `8a65251b…e45037`; installed over 2.4.0 and
  launched. The installed binary contains the Home vault/wallet strings.

## 2.4.2 — native Wallet parity

- **Saved wallets:** always visible on Wallet; create a vault, unlock/lock,
  switch, rename, delete and add wallets.
- **History:** native Wallet includes the chain history, not only Activity.
- **Private key:** reveal/copy inside the native account view, so the exported
  WIF/hex always matches the displayed address type or XRP passphrase.
- **Verification:** fast suite PASS — 91 files; analyzer/format clean.
- **Artifact:** signed `.deb` `f3aabaac…a83d0`; installed over 2.4.1 and
  launched. The installed binary contains the Saved wallets, native history and
  Private key backup strings.

## 2.4.3 — native node tests and private-key targeting

- **Nodes:** Test node for Esplora, BlockCypher and XRP server_info; four
  automated probe tests cover success, height parsing, latency and kill switch.
- **Keys:** New/existing private-key creation chooses BNB/ETH, BTC, LTC, DOGE
  or XRP, plus the UTXO address type. The backup dialog previews the address,
  the chosen type is remembered, and the app opens that network afterwards.
- **Verification:** fast suite PASS — 92 files; analyzer/format clean.
- **Artifact:** signed `.deb` `8c69d7c3…4cdec`; installed over 2.4.2 and
  launched. The installed binary contains Test node, Use on network, Address
  type and Raw private key strings.

## 2.5.0 — native Solana

- **Keys:** BIP39 + SLIP-0010 ed25519 at `m/44'/501'/account'/index'`,
  base58 addresses, raw ed25519 key import via the existing private-key flow.
- **Send:** legacy SystemProgram transfer built locally (header, keys,
  blockhash, instruction, signature), base64 broadcast, confirmation poll.
- **UI:** Solana mainnet/devnet in Networks, Home/Wallet/Send/Activity,
  history, private-key backup, node override and Test node.
- **Verification:** fast suite PASS — 93 files; solana_test 7/7; transfer
  signature verified with the independent Ed25519 verifier.
- **Still missing:** SPL USDT/USDC, Tron, TON/Gram, DEX/swaps.
- **Artifact:** signed `.deb` `75fd7c91…a9ecb`; installed over 2.4.3 and
  launched. No live Solana mainnet send was performed; the transaction bytes
  and Ed25519 signature are covered by offline tests.

## 2.6.0 — Solana SPL USDT/USDC

- **Tokens:** built-in USDT/USDC mints, balance rows, SPL Transfer
  instruction, on-chain mint add.
- **Safety:** recipient must already have a token account; ATA creation is
  deliberately disabled until derivation has an independent vector.
- **Verification:** fast suite PASS — 93 files; solana_test 9/9.
- **Still missing:** Tron, TON, ATA creation, DEX/swaps.
- **Artifact:** signed `.deb` `6ea0e37f…fdbf8`; installed over 2.5.0 and
  launched. The installed binary contains Add SPL token, USDT (SPL) and the
  token-account safety gate strings.

## 2.7.0 — native Tron TRX

- **Tron:** BIP44 coin 195, base58 T-addresses, balance, manually encoded
  TransferContract protobuf, SHA-256 secp256k1 signature with raw 0/1 recovery
  id, local signature+recovery verification, broadcast and solidification.
- **UI:** Tron mainnet/Nile in Networks, Home/Wallet/Send/Activity, history,
  private-key backup/copy, node test and endpoint override. Official TRX mark.
- **Verification:** fast suite PASS — 94 files; tron_test 11/11.
- **Still missing:** TRC20 USDT/USDC, TON, ATA creation, DEX/swaps.
- **Artifact:** signed `.deb` `46ff8a21…f9878a`; installed over 2.6.0 and
  launched. The installed binary contains the Tron page, TRX logo and
  TransferContract strings.

## 2.8.0 — Tron USDT / TRC20

- **USDT:** verified contract, balanceOf, transfer calldata, node-built
  transaction validation, signature, broadcast, contract add.
- **USDC:** not added; the supplied contract returned CONTRACT_VALIDATE_ERROR
  and getaccount was empty. No fake token.
- **Verification:** full suite PASS — 95 files; tron_token_test 10/10.

## 2.9.0 — TON + USDT jetton

- **TON:** BIP44 607, v4R2, BOC external transfer, Ed25519 verification,
  history, node test, private key reveal.
- **USDT:** verified master, jetton wallet derivation, TEP-74 body, metadata.
  Jetton send requires the recipient jetton wallet to exist.
- **Verification:** full suite PASS — 97 files; TON 24/24; BOC/body vectors
  matched @ton/ton independently.

## 2.10.0 — Solana ATA creation

- ATA/PDA + on-curve check, createIdempotent+transfer, rent guard, vectors.
- Full suite PASS — 98 files.

## 2.11.0 — XRPL issued assets + direct DEX

- TrustSet/OfferCreate/OfferCancel, book_offers direct quote, slippage,
  trust-line/balance/reserve guards. No default issuer.
- Full suite PASS — 99 files; xrp_dex 11/11; live read-only books checked.
