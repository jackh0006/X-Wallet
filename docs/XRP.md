# XRP

XRP is a native account chain, not an EVM token.

## Derivation

- BIP44 coin type: `144`
- Default path: `m/44'/144'/0'/0/0`
- Key curve: secp256k1
- Classic address: `r...`
- X-address: `X...` mainnet / `T...` testnet, optionally carrying a destination tag

The recovery phrase is the backup. If a BIP39 passphrase (25th word) was used
when the wallet was created, enter the same passphrase on the XRP page. It is
kept in memory for the session only.

## Send

The wallet reads `account_info`, `fee` and `server_state` from the selected XRP
Ledger node, then:

1. checks the destination address and X-address/tag;
2. refuses a spend that would break the base/owner reserve;
3. requires a new destination to receive at least the base reserve;
4. auto-fills fee, sequence and last ledger;
5. shows the exact payment, fee, sequence and last valid ledger;
6. signs locally, submits and polls for a validated ledger result.

The node sees the public account and payment, plus the IP unless Tor or a proxy
is active. It never sees the recovery phrase or private key.

## Not included yet

XRPL DEX swaps need issued assets and trust lines. They are a separate
milestone, not enabled here. Cross-chain swaps (XRP ↔ BTC/SOL/etc.) require a
bridge or atomic-swap protocol and are also separate.
