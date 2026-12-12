# Known Limitations

| ID | Limitation | Status |
|---|---|---|
| LIM-001 | A same-user process with write access to the wallet directory can race filesystem operations. Linux verifies destination device/inode against the committed descriptor immediately after rename, but no pathname check can prevent a replacement after that final check (or after return). The 0700 application data directory is the primary boundary. | Documented residual risk |
| LIM-002 | Non-Linux uses a less capable `dart:io` storage pipeline. | Not release-verified |
| LIM-003 | Directory fsync failure after rename leaves crash durability uncertain. | Explicitly surfaced; never reported as verified durability |
| LIM-004 | Hardware-wallet integration is outside the 1.x product scope. Cold/offline signing is the supported isolation path. | Out of scope |
| LIM-005 | Install, 20 s launch, uninstall, reinstall and an upgrade from the published 1.6.0 pass in disposable Ubuntu 24.04.5 rootfs runs for 1.6.2 (`scripts/package-smoke-proot.sh`, see `release/package-smoke.json`). A full interactive UI walkthrough and Debian/Fedora installs remain untested. | Partially verified |
| LIM-006 | A historical Android release keystore was exposed in public Git history. The current signer is `2a96a384…3ba9a`, the historical `10c13a…25b85` is in `release/android-signer-denylist.txt`, and rotation is verified for the sideloaded APK line. Users who skip signer verification can still install a forged APK. | Rotation verified; residual distribution risk documented |
| LIM-007 | Linux now uses a shared nonblocking `flock(2)` advisory lock on a no-follow, 0600 object in the app-data directory for vault and encrypted-log operations. It coordinates cooperating wallet processes only; it does not stop a same-UID program that ignores locks or replaces the lock pathname after the bounded identity check. Non-Linux remains process-local only. Independent-process race and crash-kill coverage is still incomplete. | Partially tested; release blocker |
| LIM-009 | This wallet has **no independent third-party security audit**. The self-audit, tests, SBOM and gate are engineering evidence, not an audit opinion. A `VERIFIED` release gate means the recorded checks and signature pass for one artifact; it is not an approval for real funds. | Unverified |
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
| LIM-022 | BTC/LTC/DOGE UTXO support is implemented at the core and UI level, but no live testnet transaction has been performed. | NOT TESTED on live testnet |
| LIM-023 | Taproot signing has build/determinism tests but no independent P2TR spend vector. | PARTLY verified |
| LIM-024 | PSBT, output descriptors, xprv/xpub, watch-only, RBF bumping and gap-limit discovery are not implemented. | Not implemented |
| LIM-025 | UTXO indexers (mempool.space, litecoinspace.org, BlockCypher) learn the public address and source IP unless Tor/proxy is used. | Documented privacy residual |
| LIM-026 | The UTXO UI derives only from a wallet with a recovery phrase; raw-key-only wallets cannot open it. | Scope limitation |
| LIM-027 | The signing services enforce the live session, signer address and stored spending policy for the **native** amount. Token-unit limits and a cumulative per-period budget are not enforced, and a policy change does not bump a review generation. | Partial control; documented |
| LIM-028 | A testnet-only package is built only with `XWALLET_TESTNET_ONLY=1`. The default 2.0.x build is mainnet-capable, and anyone can rebuild the source without the flag. | Build choice; documented |

| LIM-029 | Swaps use reviewed V2 routers only. Uniswap V3, concentrated liquidity, aggregator APIs, cross-chain swaps, limit orders and gasless permits are not implemented. The best V2 output is not a guarantee that no external aggregator could find a better route. | Scope limitation |
| LIM-030 | Swap token-unit and cumulative limits are not enforced by the spending policy; the native per-transaction limit and frozen switch do apply. A configured send-recipient allowlist is not applied to DEX contract calls; the exact input amount approval is the control. | Partial control; documented |
| LIM-031 | A swap can revert after broadcast if the pool moves below the reviewed minimum. Gas is still paid. Price impact and minimum received are estimates from the pool state at quote time. | Documented residual risk |

| LIM-032 | XRP support is send/receive only in 2.2.0. XRPL DEX, trust lines, issued assets, NFTs, escrow, payment channels and multi-account UI are not implemented. XRP is derived from the recovery phrase; raw-key-only wallets cannot use it. | Scope limitation |
| LIM-033 | XRP send was live-tested on XRP Ledger testnet. A mainnet send has not been performed by the project. XRP payments are irreversible and a wrong destination tag can lose funds at a hosted service. | Testnet verified; mainnet send not performed |

| LIM-034 | Solana, Tron and TON/Gram are listed under Settings → Networks as planned only. They have no key derivation, send, history or swap implementation yet. | Not implemented |
| LIM-035 | XRP and UTXO networks are opened from Settings → Networks. Their pages no longer have local network switches; the selected network is fixed on entry. | UI decision; documented |
| LIM-036 | A 3×3 pattern has less entropy than a long password. It is an app-lock convenience, not hardware-backed key isolation. The device-bound wrapper uses Argon2id + XChaCha20 and the same shared backoff, but a compromised OS can observe the pattern. | Documented residual risk |
| LIM-037 | The Android ZXing QR scanner is compiled and unit-tested at the parser/channel boundary, but no physical camera scan was performed in this environment. Decoding is local; no camera frame is uploaded. | NOT TESTED on a physical device |
| LIM-038 | Public cleartext HTTP RPC is an explicit opt-in and exposes requests to a network-path attacker. Literal link-local and documented cloud-metadata targets are blocked, but DNS rebinding or a hostile resolver is not proven blocked. | Documented residual risk |
| LIM-039 | JSON-RPC over HTTP(S) is implemented. WebSocket JSON-RPC transport is not enabled in 2.19.0; a `wss://` URL may pass the pure URL policy but the client cannot use it as a WebSocket. | Not implemented |
| LIM-040 | An EIP-681 token-transfer QR selects only a token already added to the wallet. An unknown token contract is reported and the recipient is filled without preparing a transfer; the token is never auto-imported from a QR. | Safety decision; documented |
