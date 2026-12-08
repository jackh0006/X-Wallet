# Swap

X Wallet uses reviewed on-chain V2 routers. There is no remote aggregator API.

## Supported venues

| Chain | Venues | Wrapped native |
|---|---|---|
| BNB Smart Chain (56) | PancakeSwap V2, BakerySwap V2, BiSwap V2 | WBNB |
| BNB Smart Chain testnet (97) | PancakeSwap V2 testnet | WBNB testnet |
| Ethereum (1) | Uniswap V2, SushiSwap V2 | WETH |
| Ethereum Sepolia (11155111) | not configured | — |

The router addresses are compiled into `lib/dex_venues.dart`. A quote is only
built for one of those exact routers on its own chain. Sepolia is deliberately
left out: Uniswap V2 is not officially deployed there, and guessing a testnet
router would put an unverified spender in front of an approval.

## Quote

1. The wallet asks each venue for `getAmountsOut` on the direct path and, for
   token-to-token pairs, the path through the wrapped native token.
2. The highest output wins. The display shows the venue, route, rate, pool fee
   and price impact.
3. Price impact is estimated from a small second quote on the same path. It is
   an estimate from current pool state, not a guarantee.

## Approval

- Native input needs no token approval.
- ERC-20 input uses an **exact-amount** approval for the winning router. The app
  never requests an unlimited allowance.
- USDT-style tokens get an `approve(0)` reset first when an old non-zero
  allowance is too small. That is a separate transaction.
- The approval review shows the token contract, full spender/router address,
  amount, gas simulation, fee cap and fee tier.

## Swap

- The swap is simulated with `eth_call` before signing.
- Gas is estimated with a 20% buffer.
- `amountOutMin` is fixed from the selected slippage (0.1%, 0.5% or 1.0%).
- A 20-minute router deadline is used.
- The output always goes to the wallet's own address.
- The review shows both token contracts, the full router, route, minimum
  received, price impact, gas cap and fee tier. Hold-to-confirm signs it.
- The signed transaction is persisted before broadcast. An unknown broadcast
  result is kept in Activity for review.

## Limits

- V2 only. Uniswap V3, concentrated liquidity, aggregator APIs, cross-chain
  swaps, limit orders and gasless permits are not implemented.
- Token-unit and cumulative spending limits are not enforced. The native
  per-transaction limit and the frozen switch do apply.
- A send-recipient allowlist is not applied to DEX contract calls; the exact
  input approval is the control. This is deliberate and documented.
- A swap can revert if the pool moves below the minimum. Gas is still paid.
- The selected RPC node sees the router calls, token addresses and amounts.
  Use Tor or a trusted proxy if that matters.
