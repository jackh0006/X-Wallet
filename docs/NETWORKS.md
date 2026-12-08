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
| Solana | — | Planned, not implemented |
| Tron | — | Planned, not implemented |
| TON / Gram | — | Planned, not implemented |

EVM networks share the EVM engine but each has its own node list, explorer key,
tokens and fees. Bitcoin, Litecoin, Dogecoin and XRP have their own transaction
formats; they are never forced through the EVM screens.

The Wallet page no longer carries separate UTXO or XRP cards. The network page
is the only picker. The UTXO and XRP pages no longer carry their own network
switches; the selected network is passed in.
