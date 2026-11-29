# Internal self-audit in progress — 2026-11-28

Base: `338797b62b87a6386eb63df890d6bf863e901526`, plus uncommitted changes.
This is a partial internal review, not an independent audit or approval for
large-value funds. A completed test does not prove the absence of defects.

## Findings

- **High — replacement broadcast recovery (mitigated).** Replacement and
  cancellation bytes were transmitted before their pending record was saved;
  a lost answer could be shown as not sent. Signed bytes are now saved first,
  authorization is checked again, and errors and mismatched returned hashes
  retain an unknown outcome for review. Ordinary-send errors also retain the
  signed record because a node response cannot prove the bytes were not sent.
  Tests cover ordering, save failures, revoked authorization and uncertain
  replies at the lifecycle boundary; direct replacement UI and crash/power
  loss behavior still need verification. Pending records remain in preferences.
- **Test evidence correction.** Three earlier activity-log tests did not
  exercise the stated behavior, including an empty round-trip test. They were
  replaced with tests using an unlocked test wallet and real temporary files.
  The replacement log tests and archive-preservation tests passed locally.
- **High — signing review could outlive its wallet session (mitigated).**
  A cold review retained key material across asynchronous prompts even after
  locking. Signing now checks a session generation, wallet, network and policy
  at the signing boundary; hot signing also checks before and after connecting.
  Automated tests cover cold lock/unlock during review and revoked RPC signing
  authorization. This is not a guarantee that managed memory is erased or
  that an already-started network transmission can be cancelled.
- **High — existing archives overwritten after decryption failure (mitigated).**
  Receipt and activity stores share one file per type, but derive keys from the
  active wallet. An unreadable or another wallet's archive was treated as
  empty and overwritten. Writes now refuse that state, and a failed receipt
  save retains the pending record and warns the user. Local tests cover corrupt
  files, another wallet and concurrent receipt additions. This preserves old
  data but does not implement separate multi-wallet archives: other wallets'
  new events or receipts may not be recorded until that is designed. Activity
  read failures still appear empty and background log failures are swallowed.
- **High — untrusted token metadata and address padding (fix in progress).**
  Token requests could omit the contract metadata and the cold decoder
  accepted nonzero high bytes in ABI address words. The validator now requires
  the contract to match the destination and the decoder requires canonical
  address padding. Focused regression tests pass on the working tree.
- **High — unknown token amount scaling (fix in progress).** Unknown token
  decimals were assumed to be 18, potentially misrepresenting an amount. The
  review now shows raw base units, and pending records use zero decimals for
  unknown tokens. Direct pending-record regression coverage remains open.
- **High — hidden native currency in token requests (fix in progress).**
  Approval and other token calls could carry native value while the cold
  review displayed the token amount. The validator and decoder now reject
  token requests with nonzero native value; a regression covers approval,
  allowance increase and transfer-from. Legitimate combined-value token calls
  are intentionally unsupported by this flow.
- **High — incomplete transfer-from review (fix in progress).** The review
  omitted the token owner in `transferFrom`. The decoder now extracts the
  owner and both cold review and broadcast confirmation display it. A widget
  regression covers the signing review; broadcast confirmation remains untested.
- **High — misleading cold review and pending records (fix in progress).**
  Cold signing and broadcast dialogs used BSC/BNB for every chain; a broadcast
  on Ethereum was also recorded with the BSC network key. The working tree
  uses the registry entry for the transaction chain. UI review is exercised
  for all four chains; a direct broadcast/pending-record regression is still
  needed.
- **High — BIP-39 passphrase handling (fix in progress).** Cold pairing and
  signing derived addresses without the entered passphrase, and import and
  signing trimmed whitespace. The working tree uses the exact input for
  derivation. Pairing and cold review have widget regression coverage;
  full import and physical-device workflows remain to be checked.
- **Medium — signing review overflow (fix in progress).** A long review
  overflowed a standard test viewport. The dialog now scrolls, and its
  hold-to-confirm behavior still has an automated test. Small-screen and
  accessibility testing remains necessary.
- **Medium — sender check could skip a missing field (fix in progress).**
  When a reviewed sender was supplied, `SendIntent.verify` compared it only if
  the transaction sender was non-null. Normal callers currently populate the
  field, but omission now fails closed; a regression test covers that case.
- **Privacy gap — local metadata.** `ColdWalletService` stores public pairing
  addresses, requests and signed responses in shared preferences. These are
  local, but are not encrypted by the receipt or activity-log stores; they
  reveal relationships and transaction activity to someone with file access.
  Migrating them safely requires a design for watch-only/locked access and
  replay state; it has not been implemented here. Pending transactions are
  also stored in shared preferences (`pending_txs`).
- **History retention gap.** Receipts are no longer silently evicted after
  200 entries. A write that exceeds the 5 MiB encoded-file limit is refused
  before replacing the archive; the pending record is retained. Old receipts
  previously evicted cannot be recovered. Activity logs and cold-wallet
  records remain bounded. Complete indefinite history is not implemented.
- **Replay protection (mitigation in progress).** Signed responses remain
  bounded to 20, but new request IDs are reserved before signing in a separate
  registry that does not evict entries; signing stops at 10,000 IDs. Retained
  IDs from the old registry are consulted. Already-evicted historical IDs
  cannot be recovered. Preferences are not authenticated against a local
  attacker, serialization is within one process, and power-loss durability and
  multi-process behavior have not been verified. The reservation can prevent
  retry after a crash; use a new request ID rather than clearing the registry.
- **High — cold-mode privacy test bypass (mitigation in progress).** The
  privacy-route screen could contact an IP lookup service in cold mode. The
  screen now refuses that test, and the main global and per-node HTTP clients
  reject new requests during the in-process cold transition or when persisted
  cold mode is active. The transition closes registered wallet HTTP clients;
  loopback tests exercise cancellation of global and per-node requests.
  External network links are blocked in cold mode; managed Tor is stopped on
  entry and its startup is checked before and after process creation. Data
  already sent, other processes and a process already starting are not proven
  isolated; an OS-enforced air gap is still needed.
- **Privacy gap — route visibility.** A node-specific direct route can bypass
  the global proxy or Tor setting. The route screen now discloses overrides and
  direct selection requires confirmation; the global IP test does not prove a
  node's actual path. HTTP endpoints are identified as unencrypted. Packet
  capture and device-level leak testing remain necessary.
- **Privacy gap — external browser.** Explorer links can open outside the
  wallet, where its proxy and offline controls do not govern the browser.
  Receipt and post-send explorer actions now warn before opening. Other
  external links and the browser's actual network routing remain outside
  these checks.
- **Assurance gap.** No independent audit, independent machine rebuild,
  physical Android run, or two-device air-gapped signing test has been
  performed as part of this review. The operating system can inspect a running
  wallet; runtime offline mode does not remove Android's Internet permission.

## Verification status

On the earlier source tree before the replay follow-up, the complete default
suite passed (73 files, 904 seconds; `/tmp/x-wallet-audit-suite-v4.log`,
exit 0), as did the three local Anvil integration tests and the ethers.js
signature vector and eight substitution checks. The security mutation script
killed all five selected mutations (exit 0); that is not a general security
score. After the replay follow-up, static analysis and focused cold-wallet
tests passed; the entire suite has not been rerun for this new source tree.
Earlier full-suite attempts were interrupted
to correct additional findings. These results are not release evidence: they
are not bound to a final commit or artifact, and direct pending-record and
physical-device coverage remain outstanding.
