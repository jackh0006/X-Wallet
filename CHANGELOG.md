# Changelog

## 2.19.1 — 2026-12-12 (taste build)

- Retry an uncertain broadcast on independent nodes and check the mempool and
  receipt before showing “unknown”; Activity can rebroadcast the exact saved
  signed bytes. Definitive fee/balance/gas refusals no longer leave a false
  unknown row.
- Price auto mode now queries many public providers concurrently and merges
  missing symbols in documented order: CoinMarketCap, CoinGecko, Binance,
  Coinbase, CryptoCompare, OKX, Bybit, KuCoin, Gate.io, MEXC, CoinPaprika and
  CoinLore. Partial answers never blank the page.
- Pattern cold start is repaired instead of silently falling back: setup
  refuses to save a pattern without a working device-bound wrapper, a missing
  or stale wrapper is detected on the lock screen, and the password path
  offers a one-time pattern re-save.
- The last opened vault wallet is remembered by public vault id + address and
  reopened automatically after the vault unlocks; the private key is still
  never persisted outside the encrypted vault.
- Home menu now has a direct “Show private key” action with pattern/PIN
  re-authentication, clipboard clearing and no logging.
- Compact phone layout: adaptive Material density, 68 px navigation bar,
  compact four-up Home actions, smaller hero typography and a responsive
  pattern pad; Linux keeps the roomier layout.
- Add a master **Auto-lock On/Off** switch covering both the app and the
  wallet vault. Off disables idle/background locking and lock screens and
  stores a device-key-wrapped unlock secret so a cold start opens directly;
  enabling it again deletes that secret. The UI carries an explicit warning.
- Android QR scanner: upright `fullSensor` orientation (the library forced
  landscape), back camera, explicit runtime camera permission, no app lock
  while the camera activity is open, and a visible cancel/timeout message.

## 2.19.0 — 2026-12-12 (candidate)

- Add a 3×3 **pattern app lock** with Argon2id hashing, shared backoff,
  optional wipe-after-failures, and a reusable pattern setup dialog. A
  device-bound wrapper lets the same pattern unlock a cold start, with the
  settings password as fallback.
- Add an **Android on-device QR scanner** to the Send form; camera decoding is
  local ZXing only and the result fills the recipient/amount form.
- Keep the encrypted **vault session open** across wallet switches, tabs and
  background/foreground; the settings password is entered once per cold start.
  A hot/cold/online mode change drops the cached vault keys.
- Migrate stale testnet and USD-off preferences once, add an encrypted price
  cache, batch/short-timeout price providers, and make Home repaint as prices
  arrive. Cold mode is explicitly offline and offers a confirmed switch to hot
  mode instead of a raw cold-mode exception.
- Add **exact-output swaps** (`getAmountsIn`, `swapTokensForExactTokens`,
  `swapETHForExactTokens`, `swapTokensForExactETH`), a “You receive” amount
  mode, maximum-input approvals, and exact-output review text.
- Add a live per-exchange comparison sheet with a recommended best route and
  “no live route” states.
- Add an opt-in public HTTP RPC setting with a cleartext warning; HTTPS stays
  the default. Add Blockchair alongside BscScan/Etherscan on receipts.
- Block IPv6 link-local, IPv4/IPv6 cloud-metadata endpoints and IPv4-mapped
  metadata addresses in the RPC URL policy, even when public HTTP is enabled.
- Parse EIP-681 token-transfer QRs by the `address` recipient and the token
  contract; reject non-payment contract calls instead of prefilling a send.
- Show approximate USD network fees for swap and transfer, plus fiat values
  for canonical send/swap amounts.
- Reduce the permanent bottom bar to Home, Swap, Activity and Settings while
  keeping Wallet and Send reachable from Home.
- EVM-only (BNB Smart Chain and Ethereum); native families remain locked.

## 2.17.1 — local test candidate

Native Home request logs and swap entry points, periodic USD refresh, and
market values for identified built-in native tokens. This candidate has not
passed the release gate.

All notable user-facing changes to X Wallet are recorded here. The detailed
engineering history is in [docs/CHANGELOG.md](docs/CHANGELOG.md).

## Unreleased

- Add an opt-in repeating native node latency test that stops on privacy or navigation changes.
- Reject external HTTP hosts that impersonate localhost in native node tests.
- Use a violet theme and align Solana, Tron and TON swap forms around Pay and Receive as an initial UI consistency step.
- Automatic USD prices fill missing assets from later providers and continue
  after provider failures. Missing stablecoin prices are no longer assumed to
  equal one dollar. In-flight results are discarded after the kill switch.

## 2.9.0 — 2026-12-09

- Native TON mainnet/testnet, v4R2 signing, history, node test, USDT jetton
  and on-chain jetton add. Jetton sends require an active recipient wallet.

## 2.8.0 — 2026-12-09

- Add verified Tron USDT, TRC20 balances, transfers and contract adding.
- Tron USDC is not added: the supplied contract does not exist on-chain.

## 2.7.0 — 2026-12-09

- Add native Tron TRX mainnet/Nile: BIP44 195, base58 addresses, balance,
  locally signed TransferContract, history, node test and private-key backup.

## 2.6.0 — 2026-12-09

- Add Solana SPL USDT/USDC balances, token transfer and on-chain mint add.
- Token sends require the recipient to already have a token account; ATA
  creation is deliberately not enabled yet.

## 2.5.0 — 2026-12-09

- Add native Solana mainnet/devnet: BIP44/SLIP-0010 ed25519 keys, base58
  addresses, balance, receive, locally signed SystemProgram transfers,
  history, private-key backup and node tests.
- Private-key creation/import can target Solana.
- SPL USDT/USDC tokens are not implemented yet.

## 2.4.3 — 2026-12-09

- Add Test node for native indexers/RPC with automated probe tests.
- New/existing private-key creation can target BNB/ETH, BTC, LTC, DOGE or XRP.
- Choose and remember the UTXO address type; preview the address before saving.
- Open the selected network after creating the key.

## 2.4.2 — 2026-12-08

- Always show Saved wallets on Wallet (create/unlock/switch/manage).
- Show native transaction history on the Wallet tab.
- Add private-key reveal/copy for BTC, LTC, DOGE and XRP.

## 2.4.1 — 2026-12-08

- Fix the native Wallet Send button (DOGE/LTC/BTC) to switch to the Send tab.
- Add Send to the XRP hero and the same tab navigation.
- Add a Home Vault & wallets card: create/switch/unlock vault, add wallet.

## 2.4.0 — 2026-12-08

- Make network selection global for every implemented chain; Wallet, Send,
  Activity, nodes and fees follow it without opening a chain page.
- Add native history, endpoint override and native asset settings.
- Accept 0x hex, bare hex and BTC/LTC/DOGE WIF private keys; use them on EVM,
  UTXO (all four address types) and XRP.
- Keep Tor/proxy, cold-mode, kill-switch and lock-clearing behavior on native
  requests.

## 2.3.0 — 2026-12-08

- Move all implemented networks into Settings → Networks.
- EVM choices switch the EVM workspace; BTC/LTC/DOGE/XRP open native pages
  with the selected network.
- Remove UTXO and XRP cards from Wallet and local network pickers from the
  native pages.
- Show Solana, Tron and TON/Gram as planned only; no fake actions.

## 2.2.0 — 2026-12-08

- Add a native XRP Ledger wallet: BIP44 coin 144, secp256k1, classic and
  X-addresses, optional BIP39 passphrase, reserves, destination tags, history,
  send/review/hold-to-confirm/sign/submit and validated-ledger polling.
- Add the official XRP mark locally and mainnet/testnet selection.
- Live-send verified on XRP testnet; mainnet read path verified live.
- XRPL DEX, SOL, TRX, TON and cross-chain swaps remain separate milestones.

## 2.1.0 — 2026-12-08

- Add an on-chain DEX swap page for BNB Chain and Ethereum mainnet.
- Quote the best output across PancakeSwap, BakerySwap and BiSwap (BSC) and
  Uniswap and SushiSwap (Ethereum) through their V2 router contracts directly.
- Use exact-amount approvals only, with a zero reset for USDT-style tokens.
- Simulate the swap, estimate gas with a 20% buffer, enforce a reviewed minimum
  received, show price impact, and support 0.1/0.5/1.0% slippage.
- Add a Swap action to Home and Wallet. No remote aggregator API is used.

## 2.0.1 — 2026-12-08

- Port the 1.6.1/1.6.2 security hardening into the 2.0 multi-chain line:
  service-side signing authorization, encrypted device metadata, SOCKS5
  hardening, cold-mode network gates, user-agent scrubbing, archive
  preservation and safer replacement/cancellation broadcasting.
- Keep the 2.0.x mainnet-capable build. Testnet-only packaging is now an
  explicit `XWALLET_TESTNET_ONLY=1` build choice.
- Make unlocking a saved wallet stop resetting the idle timer: keyboard
  activity counts, a fresh unlock gets a grace period, and the default
  auto-lock is five minutes instead of one.
- Reduce background traffic: no automatic price refresh or RPC connection
  while the window is not in use, and refresh only on demand or on resume.

## 2.0.0-rc.1 — 2026-11-13

- Pre-release with BTC/LTC/DOGE transparent UTXO support.
- Real regtest transactions and independent signature verification.
- MWEB and PSBT are not included; see `RISKS.md`.

## 1.6.2 — enforced testnet-only build, service-side signing policy

Use newly created test keys and testnet assets only. This candidate accepts
only BNB Smart Chain Testnet (97) and Ethereum Sepolia (11155111); mainnet
chains are refused at selection, import, signing and broadcast, and a restored
configuration cannot re-enable them.

### Changes

- Enforce the spending policy, the live wallet session and the signing address
  inside the signing services themselves, so cold signing, cold companion
  broadcast, hot signing and dust signing fail closed even when called
  directly with no screen.
- Refuse to sign while the wallet is locked or has no authenticated session.
- Treat an unreadable stored allowlist as frozen instead of silently dropping
  the restriction.
- Compile the chain allowlist into release packages and coerce a restored
  mainnet preference or a restored mainnet pairing to the testnet rules.
- Show mainnet chains as unavailable in Settings on a testnet-only build.
- Regenerate the release manifest, test inventory and status documents for
  `1.6.2+20` instead of leaving 1.6.0 evidence next to a 1.6.1 manifest.

### Known limitations

Physical-device, screen-reader and two-device signing trials remain open.
Token-unit and cumulative spending limits are not enforced. Candidate packages
are unsigned until the owner's signing ceremony, and the audit remains
internal, not independent. See the [release notes](docs/releases/1.6.2.md) and
[self-audit report](docs/SELF_AUDIT_REPORT.md).

## 1.6.1 — self-audited, testnet-only pre-release

Use newly created test keys and testnet assets only. Do not import keys
protecting real funds or send real assets. The application can select mainnet,
so users must select a testnet explicitly. The candidate is internally
self-audited and has not received an independent professional security audit.

### Known limitations

Physical-device, screen-reader and two-device signing trials remain open.
Reproducibility has been checked at a fixed path on one machine, and candidate
release artifacts and independent rebuilds remain outstanding. Parser and
mutation coverage is incomplete. The cold signing UI checks the spending policy,
while the underlying signing service relies on caller-supplied authorization. Named proxies can require bootstrap DNS, user-selected DoH is unsupported,
and prior plaintext may persist in backups, snapshots or old storage blocks.
See the [privacy model](docs/PRIVACY_MODEL.md) and
[self-audit report](docs/SELF_AUDIT_REPORT.md).

### Changes

- Encrypt device metadata with an independent password and migrate settings, pairing and pending records after verifying the encrypted copy (1326e1e).
- Refuse SOCKS5 hostname-form proxy replies before resolving the supplied name (1d38f85). DNS over HTTPS remains unsupported.
- Restrict this candidate to testnet only.

- Send SOCKS5 destination names to the proxy and require TLS 1.2 or later.

- Correct the network and native currency shown for cold transaction review,
  and record cold broadcasts under their actual network.
- Preserve exact BIP-39 passphrases during import, cold pairing and signing;
  make long signing reviews scroll on smaller screens.
- Refuse a missing transaction sender when a sender was reviewed, and show the
  active native asset in spending-limit errors.
- Reject token requests that also transfer native currency, and show the token
  owner for cold `transferFrom` reviews.
- Show unknown token amounts as base units instead of assuming 18 decimals.
- Refuse token requests with missing or mismatched contracts and reject
  non-canonical address padding in cold transaction calldata.
- Reserve cold request IDs before signing and stop signing when the replay
  registry is full rather than evicting IDs silently.
- Warn before opening a transaction in an external browser, including that the
  browser may not use the wallet's proxy or Tor settings.
- Preserve unreadable receipt and activity archives instead of replacing them;
  keep a confirmed transaction in the waiting list if its receipt cannot be
  saved safely.
- Recheck the active wallet session and spending settings immediately before
  cold and hot signing; use zero native value for cancellation policy checks.
- Block the privacy-route test in cold mode and reject new requests through
  wallet HTTP clients while persisted cold mode is active; close registered
  wallet HTTP clients when entering cold mode.
- Block external network links in cold mode and stop wallet-managed Tor when
  switching into cold mode.
- Disclose node-specific routing overrides, warn before choosing direct routing,
  and describe unavailable proxy settings and unencrypted HTTP accurately.
- Preserve receipts beyond 200 entries; reject oversized archive writes without
  replacing existing history.
- Save signed replacement and cancellation transactions before broadcasting;
  preserve uncertain broadcast outcomes for review.
>>>>>>> v1.6.2

## 1.6.0 — 2026-11-13

- Add Ethereum mainnet (1) and Sepolia (11155111) alongside BNB Smart Chain.
- Ship canonical Ethereum USDT, USDC and XAUT (Tether Gold) defaults.
- Keep explorer API keys separate per chain: BscScan for BNB, Etherscan for
  Ethereum.
- Add a user-selectable USD price provider with optional secure API keys.
- Make Home, Send, Wallet, Receipt, Activity and Settings chain-aware.
- Cold signer accepts every registered chain and rejects unknown chain IDs.

## 1.5.5 — 2026-11-12

- Transaction review now binds the **nonce and sender** to the exact signed
  transaction; a change after review refuses the signature.
- Cold pairing fingerprints cover the chain and **every** paired address.
- “Erase all data” removes known pre-1.2 application-data directories,
  including their vault and plaintext device secret.
- Android file import is capped at 8 MiB.
- Custom RPC headers cannot add cookies, referer/origin, authorization, API
  keys, host/framing headers, CR/LF or oversized values.
- The release gate has a strict source mode and a post-release verifier that
  re-downloads the published assets and checks their signatures and APK signer.

## 1.5.0 — 2026-11-10

- Android ships the native reference Argon2id library; the 64 MiB/t=3/p=4
  parameters are unchanged.
- Vault keys clear on background/idle even without a PIN.
- New PINs are 6–12 digits, trivial PINs are refused, and optional
  wipe-after-10-failures is on by default.
- Biometric unlock is strong-biometric-only; secure storage fails closed.
- Android rejects obscured overlay touches and keeps FLAG_SECURE on.
- R8 minification, resource shrinking, and Dart obfuscation for release APKs.
- New blue Material 3 theme, Home hero, Activity tab, USD toggle, adaptive icon
  and Android 12+ splash.
- Explorer/source links open in the Android browser; desktop-only storage
  controls are hidden on Android.
- English-only UI remains; no analytics, ads, accounts, or AI endpoints.

## 1.4.3 — 2026-11-10

- Show public USD values under assets on the Android dashboard, Home, and Send.
- Show the available balance and its USD value before sending.
- Keep pending transfers and saved receipts in Recent activity on Android.
- Keep the app English-only and the Linux desktop layout unchanged.
- Price lookup sends only fixed public coin IDs to CoinGecko; route test shows
  the public IP seen by the outside service.

## 1.1.0 — 2026-11-06

- Renamed the product to **X Wallet** across the application, six locales,
  window title, Android label, desktop entry, icons, documentation, and tests.
- Migrated the Debian package to `x-wallet` with
  `Provides/Replaces/Conflicts: bnb-wallet`; existing user data and the
  `/usr/bin/bnb-wallet` compatibility alias are preserved.
- Added the original X Wallet icon set.
- Added branding and free-use validators.
- Added the final internal self-audit, project completion guide, and full test
  evidence page.
- Signed the published release checksum manifest with the owner GPG key.

## 1.0.10 and earlier

See [docs/CHANGELOG.md](docs/CHANGELOG.md) for the complete history.
