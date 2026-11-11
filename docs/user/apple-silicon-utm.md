# Run ZeeOS on an Apple silicon Mac with UTM

ZeeOS runs on Apple silicon Macs as a virtual machine in UTM, a third-party app that you install
separately from UTM's official website. ZeeOS does not run directly on the Mac's hardware in
v1. Bare-metal Apple silicon is out of scope for v1 (MISSION §2).

There are two ways to get ZeeOS into UTM:

- **Option A, the prebuilt bundle** (`zeeos-<ver>-aarch64.utm.zip`). The disk is already
  installed, so there is no installer to run. This is the faster route.
- **Option B, the ISO** (`zeeos-<ver>-aarch64.iso`). You install ZeeOS into a new virtual disk, the
  same way as on a PC.

Verify your download before you use either file. See [verify-download.md](verify-download.md).

## Before you start

- **Your Mac's disk is not part of this install.** Both options use a virtual disk file that UTM
  stores for the VM. Deleting that VM deletes ZeeOS with it. Keep any work you want to keep outside
  the VM.
- **UTM's firmware does not enforce Secure Boot.** The UTM VM boots ZeeOS with Secure Boot off,
  because UTM's default aarch64 firmware has no enrolled keys (see `vm/README.md`). Secure Boot
  behaviour is tested separately in CI with AAVMF firmware, not in UTM.
- **Wayland only.** ZeeOS runs a Wayland desktop. Choose the defaults UTM offers for the display
  unless a Wayland session fails to start. Report that if it happens.

## Option A: the prebuilt bundle

1. Unzip `zeeos-<ver>-aarch64.utm.zip` after you have verified it. The result is a folder named
   `zeeos-<ver>-aarch64.utm`. A UTM bundle is a folder, so keep the folder, not just the zip.
2. Open the `.utm` folder with UTM. Double-clicking it, or using UTM's open command, should work.
   UTM's own documentation covers its menus.
3. Check the VM settings. The bundle is set up as follows, and you can change these in UTM:
   - 4 virtual CPUs and 4096 MiB of memory;
   - one VirtIO disk, holding the installed ZeeOS system;
   - virtio GPU, shared networking, clipboard sharing through the SPICE agent;
   - UEFI boot, the hypervisor on, a random number generator on, and no TPM.
4. Start the VM. The first boot runs KDE's `plasma-setup` wizard, which creates your user. The
   disk has no user and no default password until you do this. This is not the ZeeOS first-run
   wizard, which is upcoming (see [first-run-wizard.md](first-run-wizard.md)).

The bundle has been booted in a test on the maintainer's Mac, using the same disk and UTM's
firmware. Opening the bundle in UTM.app by hand is part of the Phase 6 manual gate (MISSION §14),
which has not run yet.

## Option B: install from the ISO

1. In UTM, create a new Linux virtual machine. Attach `zeeos-<ver>-aarch64.iso` as the CD/DVD
   drive and boot from it. Use UEFI.
2. Match the bundle's CPU and memory settings above. Give the VM a disk of at least 22 GiB. That is
   the same minimum as on a PC (see [windows-pc.md](windows-pc.md)). More space is better.
3. Start the VM from the ISO. In the live session, start the Calamares installer from the desktop.
4. On the partition page, choose *Erase disk* and select the VM's virtual disk. The VM's disk is
   blank, so this is the usual choice. Keep the layout the installer proposes unless you know you
   want a different one.
5. Create your user, check the summary page, and install. Restart and remove the ISO from the VM's
   drive, so the VM boots from its disk.

CI runs the aarch64 unattended install on the maintainer's Mac for the erase and LUKS2 cases.
Those are the same installer code that runs in this guide, but CI does not click through the
pages. The steps above are not yet checked by hand.

## Parallels and VMware Fusion

MISSION §2 lists Parallels and VMware Fusion as targets for the aarch64 ISO. This repository has
no test or guide content for them, so this guide does not cover them.

## Known issues

- The UTM bundle has no installer. Its first boot runs KDE's `plasma-setup`, not the ZeeOS wizard.
- Secure Boot is not enforced under UTM's firmware (see above).
- The ISO install in UTM has not been run by hand. CI covers the unattended install only.
- The interactive installer does not run ZeeOS's BitLocker, Fast Startup or dirty-NTFS checks. These
  matter only when you install next to an existing Windows disk, which is not the normal UTM case.
- Bare-metal Apple silicon is out of scope for v1.
