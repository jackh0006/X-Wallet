# Wallet privacy model

| Observer | What remains visible |
|---|---|
| ISP or DPI equipment | Direct connections reveal destination IPs. Tor or a proxy exposes the first hop, timing, duration and byte counts. Traffic patterns can identify or correlate sessions. |
| SOCKS proxy or VPS operator | Client IP, requested host, port and timing. Plain HTTP exposes content. The operator of a VPS running the wallet can inspect its memory and files. |
| Tor relay | The guard sees the client IP. The exit sees the destination and unencrypted traffic. Observers at both ends can correlate timing. |
| DNS resolver | A named proxy may require local bootstrap DNS. SOCKS destination names go to the proxy. User-selected DNS over HTTPS (DoH) is unsupported. |
| RPC, explorer or price provider | The service can read requests after TLS termination. Addresses, signed transactions, request sequences and timing can correlate activity. An external browser has its own cookies, headers and route. |
| Device administrator, malware or backup software | An unlocked wallet exposes data in memory. The metadata password unlocks device settings, watch-only data and pairing/replay records for the process session. Files copied outside the app survive an app erase. |
| Public blockchain | Broadcast transactions permanently expose addresses, amounts and contract interactions. Deleting a local receipt cannot erase a published transaction. |

Cold mode closes wallet HTTP clients. Linux also provides an offline launcher using a network namespace. Physical device isolation, DNS packet captures and system-wide traffic analysis remain outstanding. A direct node override changes the actual route. Scrubbing the User-Agent removes one identifier. TLS fingerprints and request behavior remain observable.

SOCKS5, SOCKS5h and Tor connections share a TCP client. It sends the destination hostname in the CONNECT request and closes the socket if the proxy replies with a domain-form bound address (ATYP 3). IPv4 and IPv6 bound addresses are parsed locally as bytes. Use a numeric proxy endpoint to avoid bootstrap DNS for the proxy itself.

The experimental [systemd user profile](../packaging/systemd/x-wallet-cold.service) gives the cold signer a private network namespace and a dedicated state directory. It requires a graphical user session with systemd user namespaces. Existing wallet directories are hidden. Desktop services reachable over Unix sockets, the compositor, keyring and host administrator remain trusted. A physical offline host provides a stronger boundary. Launch and persistence under this profile require validation before storing funds.

Pending records with a recorded vault ID are staged in encrypted metadata until the owning wallet is unlocked. The wallet reopens the updated account envelope before removing the staged records. Records without an owner stay in device metadata. The metadata envelope uses its own password-derived key and salt even if both passwords match.

A metadata migration removes legacy preference keys only after reopening and authenticating the encrypted copy. Filesystem snapshots, backups, legacy data-directory copies and old blocks on wear-levelled storage may retain earlier plaintext. Logical deletion cannot guarantee physical erasure.

## 2.0.1 development build

- Startup no longer opens an RPC socket. The first visible page connects when it
  needs a balance or block, and hidden tabs are not built.
- Pages refresh when wallet data changes, not on every connection-log line. A
  page that is merely sitting open does not poll.
- USD price requests remain opt-in (`Show USD` is off by default) and are not
  sent when the app resumes or merely regains focus.
- The app password and the wallet-vault password may be the same. When they
  match, the saved-wallet list opens once per session without a second prompt.
  If they differ, the vault asks for its own password; the app password is
  never written to disk.
- The idle lock uses a monotonic clock, counts keyboard input, and gives a
  fresh unlock a short grace period. The wallet still clears signing keys when
  it goes to the background.
- The package launcher sets `umask 077`, and the application repairs a
  group/world-readable data directory to mode 0700 before using it.

These changes reduce background traffic and accidental locking. They do not
change the observer table: a direct RPC, explorer or price request still
reveals the destination and the request to that provider. Tor or a trusted
proxy is still required to hide the source IP and destination from the local
ISP.


## 2.1.0 — DEX swap visibility

A swap quote is read directly from the compiled DEX router contracts through
the selected RPC node. No remote aggregator API receives the wallet address or
the trade size. The RPC node still sees:

- the router address and pool path it is asked to quote;
- every quoted amount and the final `eth_estimateGas` / `eth_sendRawTransaction`;
- the wallet's IP unless Tor or a proxy is active.

The public chain then sees the swap transaction, the router, the input amount
and the output transfer. That is public blockchain data. The app does not send
the user's name, contacts, seed, key or other accounts to the router.

## 2.2.0 — XRP

The XRP JSON-RPC node sees the queried classic account, payment destination,
destination tag, amount, sequence and source IP (unless Tor or a proxy is
active). It never sees the recovery phrase, BIP39 passphrase or private key.
XRP history is requested only when the XRP page is open. The XRPL DEX is not
enabled in this build, so no issued-asset or order-book data is sent.

## 2.4.0 — native workspaces and custom endpoints

Bitcoin, Litecoin, Dogecoin and XRP now use the same Wallet/Send/Activity tabs
as EVM. Their requests still go through `createRpcClient()`: Tor, a configured
proxy, the cold-mode guard, the network kill switch and the no-user-agent policy
apply unchanged. The app does not poll; a tab fetches when it is opened or when
the user taps Refresh.

The native node/indexer sees the public address being queried, the transaction
it is asked to broadcast and the source IP (unless Tor/proxy is active). It
never sees the recovery phrase, BIP39 passphrase or private key. A custom native
endpoint is stored as a public URL, must use HTTPS (except the existing
localhost/LAN/.onion rule), and is shown in Settings. Changing it never exports
keys or history.

A raw private-key wallet derives the selected address locally. The key stays in
memory; it is cleared when the wallet locks, the signing session changes or the
app leaves the foreground. Native pages clear their derived account on the same
events.
