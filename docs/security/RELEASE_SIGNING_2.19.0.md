# X Wallet 2.19.0 — release signing and custody record

This record describes how the 2.19.0 Linux and Android artifacts were signed.
It is public verification information, not a claim that a host, account or
phone is impossible to compromise.

## Artifact identities

| Item | Identity |
|---|---|
| Source commit | `9009e93adc49d09e9078ff9af93f32306e8efcfd` |
| Version | `2.19.0+51` |
| Linux package | `x-wallet-2.19.0-amd64.deb` |
| Android arm64 | `x-wallet-2.19.0-android-arm64.apk` |
| Android universal | `x-wallet-2.19.0-android-universal.apk` |
| OpenPGP signer | `CC819EF5E109A1518E840379D8C0CEC84BCCE06B` (key ID `D8C0CEC84BCCE06B`) |
| OpenPGP public key | `docs/keys/x-wallet-signing-key.asc` |
| OpenPGP key type | Ed25519 primary, Curve25519 encryption subkey, created 2026-10-09, expires 2028-10-08 |
| Android signer certificate SHA-256 | `2A96A384EB0DB55BB4FB0FB2107DF386EEC595B38BC46225EF9B18309D93BA9A` |

The Android certificate is the approved post-rotation identity. The historical
compromised certificate is listed in `release/android-signer-denylist.txt`.
No private key, keystore or passphrase is stored in this repository.

## Custody controls used for this release

- The OpenPGP secret key files were passphrase-protected. Presence was checked
  without exporting or printing secret material.
- The OpenPGP passphrase and Android keystore password were supplied through
  owner-only files and environment variables. They were never placed in an
  argument list, a build log, a shell history entry or the repository.
- The owner-only secret directory was mode `0700`; the passphrase file and the
  keystore target were mode `0600`.
- The Android password file was decrypted into a temporary `0700` directory,
  exported only as `BNB_STORE_PASS`/`BNB_KEY_PASS` for `apksigner` and Gradle,
  and deleted when the build exited.
- After the APK build, the build log was scanned for the literal keystore
  password; a match would have failed the release.
- The Linux package was built in a clean detached worktree at the exact source
  commit. The APKs were built from the same commit.
- `SHA256SUMS` covers the `.deb`, both APKs and the docs bundle. It is signed
  with the owner key; the `.deb` and each APK also carry their own detached
  OpenPGP signatures.
- The final signatures were verified against a temporary keyring containing
  only the committed public key, not the owner's full keyring.
- The signed tag `v2.19.0` is created with the same OpenPGP identity.

## Public verification

```bash
# 1. Import only the published public key.
gpg --import docs/keys/x-wallet-signing-key.asc
gpg --fingerprint CC819EF5E109A1518E840379D8C0CEC84BCCE06B
# Must print: CC819EF5E109A1518E840379D8C0CEC84BCCE06B

# 2. Verify the combined checksum manifest and every artifact.
gpg --verify SHA256SUMS.asc SHA256SUMS
sha256sum -c SHA256SUMS

# 3. Verify the per-artifact detached signatures.
gpg --verify x-wallet-2.19.0-amd64.deb.asc x-wallet-2.19.0-amd64.deb
gpg --verify x-wallet-2.19.0-android-arm64.apk.asc x-wallet-2.19.0-android-arm64.apk
gpg --verify x-wallet-2.19.0-android-universal.apk.asc x-wallet-2.19.0-android-universal.apk

# 4. Verify the Android signer certificate, not just the file hash.
apksigner verify --print-certs x-wallet-2.19.0-android-arm64.apk
apksigner verify --print-certs x-wallet-2.19.0-android-universal.apk
# Signer #1 certificate SHA-256 digest must be:
# 2A96A384EB0DB55BB4FB0FB2107DF386EEC595B38BC46225EF9B18309D93BA9A
```

`release/evidence.json` binds the checks and artifact hashes to
`9009e93adc49d09e9078ff9af93f32306e8efcfd`. The GitHub `release-verify`
workflow repeats the checksum, OpenPGP and Android signer checks from a clean
runner.

## What this does not prove

- It does not prove the owner's workstation, GitHub account or phone is free
  of malware or account takeover. Use full-disk encryption, a hardware-backed
  second factor on GitHub, and an offline backup of the signing material.
- The Android key is a password-protected JKS file, not a hardware security
  module. A copied keystore plus its password is sufficient to sign a forged
  APK; certificate pinning is the defence for users who verify it.
- The project is AGPL-3.0-or-later and its source is public. Signing proves
  which artifacts came from this source and key; it cannot prevent others from
  copying or forking the source.
- There is no independent third-party security audit. The 2.19.0 record is an
  internal self-audit.
