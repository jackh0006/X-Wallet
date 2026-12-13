# X Wallet 2.19.2 migration and recovery guide

This candidate upgrades local vault envelopes from v2 (`BNBVL004`) to v3
(`BNBVL005`). The migration is automatic on the next successful password +
device-key unlock. It is designed to be crash-safe; it is not a substitute for
a portable backup.

## What protects a v3 vault

A v3 file contains one random data encryption key (DEK) wrapped by a key
derived from **both**:

1. Argon2id over your vault password (64 MiB, t=3, p=4), and
2. the device secret held by this installation.

Neither factor alone unwraps the DEK. On Linux the device secret is currently
an owner-readable file in the application data directory, not a hardware key.
A copied application directory without the password is therefore inert, but a
copy of the directory **and** knowledge of the password is not. Migration
cannot revoke a legacy copy, backup, seed or private key that was already
copied.

## Automatic migration

On unlock, the wallet:

1. authenticates and decrypts the v1/v2 file;
2. validates every account address and key before writing;
3. writes a mode-0600 `<vault>.pre-v3.bak`;
4. writes the v3 file atomically;
5. reads it back, decrypts it, and compares the complete account payload;
6. shreds the temporary legacy copy only after all checks pass.

If the process is interrupted, the original vault remains at the vault path or
the backup. The next unlock retries the migration. A v3 file plus a leftover
backup is accepted only after the v3 file decrypts; the backup is then
removed. Low disk space or a failed read-back leaves the original in place and
reports a migration error instead of creating an empty wallet.

## Portable disaster recovery is separate

Use **Settings → Backup → Export encrypted backup**. That file is a portable
`BNBBKP01` envelope encrypted with its own password only, with Argon2id +
XChaCha20-Poly1305. It is deliberately independent of the device key so it can
restore on a replacement device.

- What it contains: the selected vault's account records (labels, addresses,
  private-key material and recovery phrases).
- What unlocks it: the backup password. It is offline-guessable if that
  password is weak; use a strong unique password and store the file offline.
- What it restores: the accounts in that vault, re-encrypted under the new
  device's v3 key. Import requires explicit confirmation and is rolled back on
  a wrong password, malformed input, or failed verification.
- A portable backup does not restore device preferences, logs, receipts, or
  the old device secret.

The v3 vault file itself is **not** a portable backup. Keep a `BNBBKP01`
backup and an offline copy of every recovery phrase/private key.

## Wipe setting migration

Older releases defaulted to erasing local data after 10 wrong PIN/pattern
attempts. That inherited value is no longer treated as consent. On upgrade it
migrates to **off** unless the user explicitly enables destructive erase in
2.19.2 and acknowledges that every account has independent recovery material.
A canceled biometric prompt with an empty PIN does not count as a wrong
attempt.

## If migration fails

1. Do not import the vault into a new empty file or create a new wallet.
2. Keep the vault file, `<vault>.pre-v3.bak` if present, and the device secret
   directory.
3. Use the portable backup and recovery phrases on a separate device.
4. Report the exact on-screen error and the filenames present; never send a
   password, seed, private key, or device secret.

## High-value mode

High-value mode is a watch-only coordinator for an independently held offline
signer. It is not hardware-backed or threshold custody. The online device
holds no private key, disables secret reveal, requires an app lock and
auto-lock, and refuses to switch to a hot wallet while enabled. Verify every
recipient, chain, amount and fee on the offline signer's own display.
