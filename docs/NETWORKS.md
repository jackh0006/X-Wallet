# Networks

One place chooses the network: **Settings → Networks**.

| Network | What opens | Status |
|---|---|---|
| BNB Smart Chain mainnet/testnet | EVM workspace, tokens, nodes, swaps | Working |
| Ethereum mainnet/Sepolia | EVM workspace, tokens, nodes, swaps | Working |
| Bitcoin mainnet/testnet | Native UTXO page, send/receive | Working |
| Litecoin mainnet/testnet | Native UTXO page, send/receive | Working |
| Dogecoin mainnet/testnet | Native UTXO page, send/receive | Working |
| XRP Ledger mainnet/testnet | Native XRP page, send/receive | Working |
| Solana mainnet/devnet | Native SOL page, send/receive/history | Working (SOL only) |
| Tron | — | Planned, not implemented |
| TON / Gram | — | Planned, not implemented |

EVM networks share the EVM engine but each has its own node list, explorer key,
tokens and fees. Bitcoin, Litecoin, Dogecoin and XRP have their own transaction
formats; they are never forced through the EVM screens.

The Wallet page no longer carries separate UTXO or XRP cards. The network page
is the only picker. The UTXO and XRP pages no longer carry their own network
switches; the selected network is passed in.

## 2.4.0 — one workspace, not separate pages

Selecting a network in **Settings → Networks** now changes the global workspace:

- **Wallet** shows that network's balance, address, receive actions and status.
- **Send** shows that network's native send form.
- **Activity** shows that network's history.
- **Settings → node/assets/history** follow the same selection.

EVM networks continue to use the EVM engine and node book. Bitcoin, Litecoin,
Dogecoin and XRP use their own address and transaction format inside the same
Wallet/Send/Activity tabs. A network never opens a second page from the picker.

The selection is persisted. Testnet-only builds disable MAINNET for every
family, not only EVM.

## Private-key wallets

The Create wallet dialog accepts:

- `0x` + 64 hex,
- bare 64 hex,
- a Bitcoin/Litecoin/Dogecoin WIF.

The key is a standard secp256k1 key. It is available in the EVM workspace and in
the native workspaces. In Bitcoin/Litecoin/Dogecoin, choose Legacy P2PKH, Nested
SegWit P2SH-P2WPKH, Native SegWit P2WPKH or Taproot P2TR. In XRP, the key maps to
a classic `r…` address. A recovery-phrase wallet derives all networks from the
same BIP39 phrase with each chain's standard coin type.

## Solana (2.5.0)

Solana uses ed25519 SLIP-0010 derivation at `m/44'/501'/account'/index'`.
Native SOL transfers are built locally as legacy SystemProgram transactions,
signed with Ed25519 and submitted base64. SPL USDT/USDC tokens, Associated
Token Accounts and Solana swaps are **not implemented** in this build.
