# Install ZeeOS on an Intel Mac

**Status: best effort.** No test in this repository runs ZeeOS on an Intel Mac, and the Phase 6
manual gate (MISSION §14) does not cover Intel Macs. Read every step below as a plan that has not
been checked on hardware. Do not install on a Mac whose data you cannot replace.

The image for this platform is `zeeos-<ver>-x86_64.iso`, the same image as for PCs. The
Intel Mac notes in MISSION §4 (Option-key boot, T2 Macs best effort) are targets, not tested results.

## Before you start

- **Back up the whole Mac.** Use Time Machine or a full copy to another drive, and check that it can
  be restored before you start. Nothing in the shipped installer protects macOS partitions. The
  NTFS checks in ZeeOS's installer do not cover APFS, and the interactive install does not run them
  anyway (see the known issues in [windows-pc.md](windows-pc.md)).
- **Do not install alongside macOS yet.** No test in this repository covers an install next to
  macOS. Use a Mac whose internal disk you can erase, or a disk you have dedicated to this test.
  Erasing removes macOS and all data on the selected disk.
- **BitLocker and Fast Startup do not apply to macOS,** but if the Mac also has a Windows partition
  (Boot Camp), the Windows steps in [windows-pc.md](windows-pc.md) apply to that partition too,
  including fully decrypting BitLocker before you install. Suspending it is not enough.
  Those steps are not tested on a Mac.
- **Verify the ISO first.** See [verify-download.md](verify-download.md).

## 1. Make the USB drive

Use Balena Etcher on macOS, or `dd` as described in [usb-media.md](usb-media.md). Rufus runs
only on Windows. Neither tool has been tested with ZeeOS on a Mac.

## 2. Boot from the USB drive

1. Shut the Mac down completely, plug in the USB drive, and turn the Mac on while holding the
   Option (Alt) key.
2. Choose the USB drive from the startup manager. Its name is set by the drive's firmware and may
   read "EFI Boot".

If the USB drive does not appear, the Mac's security settings may block external boot. On a T2
Mac, the setting that controls this is in macOS Recovery under Startup Security Utility. The
repository does not document the required setting, and it has not been tested. Changing the setting
lowers the Mac's security, so only the Mac's owner should decide to do it. Check Apple's current
support documentation before you change it.

## 3. Install

The installer steps are the same as on a PC. Follow section 3 of [windows-pc.md](windows-pc.md),
with these differences:

- Choose *Erase disk* on the disk you have decided to use, or *Manual* with a layout you have
  checked. Do not choose *Install alongside* with a macOS volume.
- Expect the boot menu to change. Apple's firmware may list the ZeeOS entry separately from its
  own. Whether ZeeOS's GRUB menu appears from Apple's startup manager is not verified.

## 4. Secure Boot

The behaviour of Secure Boot on Intel Macs is not verified. ZeeOS's boot chain is Microsoft-signed
shim, then Fedora-signed GRUB and kernel. Whether Apple's firmware accepts that chain has not been
tested. Do not change Secure Boot settings on a Mac for this install without a way to restore them.

## Known issues

- Untested on any Intel Mac. The T2 requirements in MISSION §4 are not documented in the repository.
- The ZeeOS installer has no macOS-specific handling. Installing next to macOS is untested.
- The interactive installer does not run ZeeOS's BitLocker, Fast Startup or dirty-NTFS checks.
- The Option-key boot path and the GRUB menu on Apple firmware are unverified.
- Wayland only: if the Mac's graphics do not offer a Wayland session, ZeeOS will not start a desktop.
