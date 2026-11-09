# Verify your download

Check every ZeeOS download before you write it to a USB drive or open it in a virtual machine.
This page summarises the steps. The authoritative version, including key rotation, is
[security/VERIFY.md](../../security/VERIFY.md). If the two ever disagree, follow `security/VERIFY.md`.

Verification does two things. It proves that the checksum list was signed by the ZeeOS release
key, and it proves that your file matches that list. Both checks are needed. A checksum alone
can be replaced together with the file it describes.

## 1. Download the files

From the same tagged release on the
[ZeeOS releases page](https://github.com/zeewolf121-rgb/zeeos/releases), download into one new,
empty folder:

- the image you want, for example `zeeos-<ver>-x86_64.iso` (`<ver>` is the release version);
- `SHA256SUMS` and `SHA256SUMS.minisig`;
- `zeeos-ci.pub`, `zeeos-ci.pub.minisig` and `zeeos-root.pub`.

Verify a `.utm.zip` before you extract it.

## 2. Install minisign

minisign is a small signature tool. Get it from its
[official project page](https://jedisct1.github.io/minisign/), which links Windows, macOS and
Linux builds. On Windows, put `minisign.exe` on your PATH and run the commands below in PowerShell.

## 3. Confirm the root key

Before you trust the signatures, compare the complete root public key (the second line of
`zeeos-root.pub`) with a copy you already trust, or with a value the ZeeOS owner confirmed to you
through a separate channel. A matching short key ID on the release page is not enough, and a key
that came in the same download is not a trust anchor. The release notes list the key values.
Do not continue if you have no trusted copy yet. Ask first.

## 4. Check the manifest signatures

Run these two commands, in this order, from the download folder:

```text
minisign -Vm zeeos-ci.pub -p zeeos-root.pub
minisign -Vm SHA256SUMS -p zeeos-ci.pub
```

The first checks the root key's signature on the CI key. The second checks the CI key's
signature on the checksum list. Both must report success. Stop if either one fails, a file is
missing, or the root key is one you do not recognise.

## 5. Check the image bytes

Find the line for your exact filename in `SHA256SUMS`, then compare its 64-character SHA-256 value
with the hash of your file. Letter case does not matter. Every digit must match.

Windows PowerShell:

```powershell
Get-Content .\SHA256SUMS
Get-FileHash -Algorithm SHA256 '.\zeeos-<ver>-x86_64.iso'
```

macOS:

```sh
cat SHA256SUMS
shasum -a 256 'zeeos-<ver>-x86_64.iso'
```

Linux:

```sh
cat SHA256SUMS
sha256sum 'zeeos-<ver>-x86_64.iso'
```

If you downloaded every file listed in `SHA256SUMS`, you can check them all at once. On Linux,
run `sha256sum -c SHA256SUMS`. On macOS, run `shasum -a 256 -c SHA256SUMS`. Every listed file must
report `OK`. A missing file counts as a failure in this mode.

If a digest does not match, discard that file and download it again. If it still fails, check the
release notes for a withdrawal or security notice before you try again. A valid signature on an old
release does not show that the release is still the current one.

## What this does not check

These checks authenticate the release files. They do not check how firmware treats the boot
loader. That is a separate question, covered in
[security/SECURE-BOOT.md](../../security/SECURE-BOOT.md).

The release pipeline runs the same chain in CI after publishing (`scripts/verify-release.sh`, the
`verify-release` job in `.github/workflows/release.yml`). That run checks the published release,
not your copy of it, so do the steps above yourself.
