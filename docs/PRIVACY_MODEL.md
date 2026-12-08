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
