# 008: Reserve cold request IDs before signing

Status: unreleased mitigation; independent review and device testing remain.

Cold signing reserves an ID in local preferences before producing a signature.
The service serializes sign operations within its isolate, refuses malformed
registries and refuses new IDs at 10,000 entries instead of evicting old IDs.
A cached response can be returned only after its signature is reverified.
Retained version-1 IDs and cached response IDs are included in the version-2
registry; IDs already evicted by version 1 cannot be reconstructed. A reservation with no saved
response fails closed, so the user must create a request with a new ID.

Preferences do not protect the registry from a local attacker or prove
power-loss durability. The lock is not inter-process or cross-isolate. Erasing
app data also erases the registry. The registry's fixed capacity prevents
unbounded growth but requires a future carefully reviewed archival strategy.
No claim of absolute replay prevention is made.
