# Node verification — 2026-12-11 (UTC)

Read-only live probes of the default endpoints. No keys, addresses or balances
were sent. These results prove reachability and chain identity at this time;
they do not prove future uptime or Tor routing.

| Chain | Endpoint | Probe | Result |
|---|---|---|---|
| BSC | `https://bsc-dataseed.binance.org` | `eth_chainId` | `0x38` (56) |
| Ethereum | `https://ethereum-rpc.publicnode.com` | `eth_chainId` | `0x1` (1) |
| Bitcoin | `https://mempool.space/api` | `blocks/tip/height` | 979698 |
| Litecoin | `https://litecoinspace.org/api` | `blocks/tip/height` | 3228203 |
| Dogecoin | `https://api.blockcypher.com/v1/doge/main` | chain document | height 6494260, hash `bcee862b…6e0d` |
| XRP Ledger | `https://xrplcluster.com/` | `server_info` | `server_state: full`, validated ledger 108918789, build 3.4.1 |
| Solana | `https://api.mainnet-beta.solana.com` | `getHealth` | `ok` |
| Tron | `https://api.trongrid.io` | `getnowblock` | block 88776989 |
| TON | `https://toncenter.com/api/v2` | `getMasterchainInfo` | masterchain seqno 111165665 |

## Notes

- Each probe returned the expected chain identity/height, not just HTTP 200.
- Solana's public endpoint is rate-limited; a 429 fails closed in the app.
- Dogecoin's BlockCypher endpoint is a third-party indexer; it can rate-limit.
- TronGrid and TonCenter public tiers are rate-limited.
- This is a point-in-time read-only check. It is not a live Tor capture and does
  not prove a node will remain available.
