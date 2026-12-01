# Internal self-audit record — 2026-11-30 (1.6.2 candidate)

Base: `831d4e301adc8b10061f0978d7d6643ed79f0f31` (branch
`audit/cold-review-hardening`), candidate source version `1.6.2+20`.

This is a partial internal review of the two controls this update changes. It
is not an independent audit, not a release approval, and not evidence that
funds are safe. Use testnet only.

## Finding F2 — authorization at the signing boundary

**Previous state (open).** The cold-signing screen checked the spending policy
and passed an optional `isAuthorized` callback. `ColdWalletService` accepted
the callback and did not apply the policy itself. Hot signing
(`RpcService.signOnly`) applied no policy at all. A direct service call, an
integration or a future feature could therefore sign without the screen's
checks.

**Change.** `lib/signing_authority.dart` is now the single gate and is called
from the services:

- `ColdWalletService.signRequest` / `signRequestWithKey` — before validation
  work and again immediately before the signature is produced, after the
  replay reservation awaits storage;
- `ColdWalletService.broadcastResponse` — before signed bytes reach the node;
- `RpcService.signOnly` — immediately before `signTransaction`;
- `RpcService.sendDustTransaction` — before a real signature is produced.

The gate requires (1) a live authenticated session registered by `AppState`
and false before initialisation, on lock and on app-lock; (2) the session
address to equal the account that would sign; (3) the compiled chain allowlist;
and (4) the spending policy read from durable storage at that moment. The
caller callback still runs and can only revoke.

**Evidence.** `test/signing_boundary_test.dart` enters through the service API
with no screen and covers: frozen policy, per-transaction limit, allowlist,
unreadable allowlist (fails closed), no session, mismatched session account,
chain refusal at request creation and at signing, and the hot `signOnly` path
for frozen policy, missing session and chain refusal.
`test/cold_wallet_service_test.dart` adds a frozen-policy refusal on the
companion broadcast path.

**Status: closed for native value, session, signer identity and chain; the
finding stays open overall.** Not implemented: token-unit and cumulative
limits, a review generation bumped by policy changes, fee-replacement policy
beyond the shared native-value check, and any physical-device confirmation.

## Finding F4 — actual network isolation (unchanged, except chain scope)

The chain allowlist is now compiled in and enforced, which limits this build to
testnet chains. Network isolation itself is unchanged: named SOCKS endpoints
can still require local bootstrap DNS, per-node direct overrides remain a
distinct route, the Android main manifest still requests INTERNET, and the
Linux cold profile is still experimental. No packet capture was taken for this
update. The finding remains open.

## What this record does not establish

- No independent reviewer has seen the construction.
- No physical device, screen reader or two-device signing trial was performed.
- The testnet-only define is proven by unit tests at the library level and by
  the build scripts; the packaged binary itself was not inspected on a device.
- A passing command proves the recorded property for the recorded commit only.
