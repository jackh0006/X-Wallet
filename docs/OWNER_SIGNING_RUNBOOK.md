# Owner signing runbook — 1.6.2+20

This runbook is for the **owner**, on their own machine, after the release gate
for the exact candidate says `VERIFIED`. It exists so the coding AI never
receives a private key, a keystore password or a GPG passphrase.

## Rules the AI followed

- The AI did not open, copy or read `~/.x-release/`,
  `~/x-wallet-data-backup-*`, any `credentials.txt`, any `.jks`, or any
  private-key or recovery-phrase file.
- No signing command was run by the AI. The AI produced unsigned artifacts and
  this procedure.
- Do not paste a password, keystore path with credentials, seed phrase or
  private key into an AI chat, a commit, an issue or a log.

## Preconditions

1. `python3 scripts/release-gate.py --require-source` reports `VERIFIED` for the
   commit that produced the artifact you are about to sign. Do not sign an
   artifact from a different commit than the evidence bundle.
2. This is still a **testnet-only, self-audited candidate**. Signing a package
   makes its bytes checkable; it does not make the wallet safe for real funds.
3. Confirm the expected signing identity out of band before signing. Two
   different identities exist here: the GPG release key and the Android
   keystore. They are independent.

## Linux `.deb`

Build (unsigned) from the exact source commit:

```sh
cd /home/mhh06/x-wallet-work
git rev-parse HEAD
git status --short          # must be empty
bash scripts/build-deb.sh   # no BNB_GPG_KEY: leaves the .deb unsigned
```

Sign in your own terminal. GPG asks for your passphrase through pinentry; the
passphrase never enters this repository, a log, or an AI session.

```sh
gpg --list-secret-keys --with-fingerprint --keyid-format=long
# Compare the fingerprint with the one you published through a trusted channel.

scripts/sign-release.sh \
  --deb "$HOME/Downloads/X Wallet/x-wallet-1.6.2-amd64.deb" \
  --key <FULL_40_HEX_FINGERPRINT>
```

Verify, in a clean keyring:

```sh
scripts/verify-release-signature.sh \
  --deb "$HOME/Downloads/X Wallet/x-wallet-1.6.2-amd64.deb" \
  --sums "$HOME/Downloads/X Wallet/SHA256SUMS" \
  --sig "$HOME/Downloads/X Wallet/SHA256SUMS.asc" \
  --fingerprint <FULL_40_HEX_FINGERPRINT>
```

### Record the signature and close the gate

Verification needs no secret, so it can be recorded by anyone:

```sh
python3 scripts/record_check.py --id deb-signature \
  --log /tmp/opencode/evidence-1.6.2/deb-signature.log -- \
  scripts/verify-release-signature.sh \
  --deb "$HOME/Downloads/X Wallet/x-wallet-1.6.2-amd64.deb" \
  --sums "$HOME/Downloads/X Wallet/SHA256SUMS" \
  --sig "$HOME/Downloads/X Wallet/SHA256SUMS.asc" \
  --fingerprint <FULL_40_HEX_FINGERPRINT>
```

Then update `release/evidence.json` by hand (never invent values):

- `deb-signature` row added to `checks` (the recorded row, unedited);
- `artifactSigned`: `true`;
- the linux artifact's `signed` and `signatureVerified`: `true`;
- a `signature` object with `algorithm`, `file` (`SHA256SUMS.asc`),
  `fingerprint`, `keyId` and `sha256Signature` (the SHA-256 of the `.asc`);
- remove `deb-signature` from `pendingReleaseChecks`;
- `status`: `VERIFIED FOR TESTING` (not `RELEASE APPROVED` before the
  independent audit).

Regenerate and re-run, then commit:

```sh
python3 scripts/release_manifest.py
python3 scripts/generate_docs.py
python3 scripts/check_release_identity.py
python3 scripts/release-gate.py --require-verified \
  --artifacts-dir "$HOME/Downloads/X Wallet"
```

Expected after signing: identity PASS, release gate `VERIFIED`.

`sign-release.sh` refuses to continue if the key is missing or ambiguous. It
never generates or imports a key.

## Android APK

Run this yourself in your own terminal. Exporting the passwords into a command
the AI runs would put them in that process's environment and shell history.

The approved release keystore on this machine is reachable at a stable path:

    $HOME/.x-release/ANDROID-RELEASE-KEY.jks   alias: x-wallet
    certificate SHA-256:
    2A96A384EB0DB55BB4FB0FB2107DF386EEC595B38BC46225EF9B18309D93BA9A
    password: android-x-wallet-1.5.3.password.gpg (GPG-encrypted)

`~/.x-release/x-release.jks` is a **different** identity (`E8169CCC…`). An APK
signed with it cannot upgrade over a published install. `ANDROID-RELEASE-KEY.jks`
is a symlink to the real keystore; the `RELEASE-KEY-INFO.txt` flag beside each
keystore records which is which. The password file is
`android-x-wallet-1.5.3.password.gpg` next to the real keystore (GPG-encrypted).

```sh
cd /home/mhh06/x-wallet-work
export BNB_KEYSTORE="$HOME/.x-release/ANDROID-RELEASE-KEY.jks"
export BNB_KEY_ALIAS=x-wallet
export BNB_STORE_PASS=<store password>
export BNB_KEY_PASS=<key password>
export BNB_EXPECTED_SIGNER_SHA256=2a96a384eb0db55bb4fb0fb2107df386ecc595b38bc46225ef9b18309d93ba9a
export BNB_RELEASE_OWNER_APPROVED=1
bash scripts/build-apk.sh
unset BNB_STORE_PASS BNB_KEY_PASS
```

Verify the signature, the application ID, the version code and that the
certificate fingerprint is the approved replacement — not the denylisted
historical signer:

```sh
scripts/verify-android-signer.sh --apk <path-to-apk>
apksigner verify --verbose --print-certs <path-to-apk>
```

`build-apk.sh` refuses to build without the owner approval flag and the
expected signer digest. A missing keystore is a hard error by design.

## Tag

Only after the artifacts are signed and verified:

```sh
git tag -s v1.6.2 -m "X Wallet 1.6.2 (testnet-only candidate)"
git verify-tag v1.6.2
git push origin audit/cold-review-hardening
git push origin v1.6.2
```

Then record the real artifact hashes and signature results in
`release/evidence.json`, re-run `python3 scripts/check_release_identity.py`
and `python3 scripts/release-gate.py --require-verified --artifacts-dir <dir>`,
and commit that evidence. Never edit a version number or a digest to make a
check pass.

## If something goes wrong

- Wrong passphrase: nothing is signed; retry.
- Key or keystore lost: do not mint a replacement silently. Follow
  `docs/security/INCIDENT_2026-11-KEYSTORE.md` and
  `release/android-signer-denylist.txt`, publish the change through a trusted
  channel, and plan rotation.
- Published a bad artifact: never re-use the tag or overwrite the asset.
  Publish a revocation notice and a new version.
