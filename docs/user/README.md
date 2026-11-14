# ZeeOS install guides

These guides explain how to get ZeeOS running on each kind of machine, and how to check that
your download is genuine before you use it. They describe what the repository does today.
Anything marked **upcoming** is planned for Phase 6 and is not in the images yet.

## Read this first

- **Back up your files before you install anything.** Installing alongside Windows changes
  the partition table. The installer's own backup confirmation is not in the interactive
  install yet (see the known issues in each guide), so the backup is your job.
- **Windows PCs:** BitLocker and Fast Startup can make a Windows partition unsafe to resize.
  Fully decrypt BitLocker before you install alongside Windows. Suspending it is not enough. In
  v1.0 the installer refuses a disk that still has a BitLocker volume, suspended or not, and also
  refuses erasing such a disk. The interactive installer does not run that check yet (#346), so
  follow the Windows guide's steps by hand before you start the installer.
- **Verify the download** before you write it to a USB drive or open it in a VM. See
  [verify-download.md](verify-download.md).

## Guides

| Guide | For | Status |
|---|---|---|
| [verify-download.md](verify-download.md) | Everyone. Checks the signed checksum manifest and the image bytes | Written against `security/VERIFY.md`. Commands not yet run by the release gate |
| [usb-media.md](usb-media.md) | Making a bootable USB drive from the ISO | Written. Rufus and Etcher steps not yet tested by the release gate |
| [windows-pc.md](windows-pc.md) | x86_64 PC, with or without Windows (dual boot) | CI-tested in QEMU only. Real hardware pending |
| [intel-mac.md](intel-mac.md) | Intel Mac | Best effort. No test in this repository |
| [apple-silicon-utm.md](apple-silicon-utm.md) | Apple silicon Mac with UTM, using the ISO or the `.utm.zip` bundle | Bundle boot CI-tested on the maintainer's Mac. Opening it in UTM by hand pending |
| [virtual-machines.md](virtual-machines.md) | VirtualBox, VMware, Hyper-V, QEMU (x86_64 ISO) | Not tested in this repository |
| [first-run-wizard.md](first-run-wizard.md) | First login setup | **Upcoming** (Phase 6, P6-5) |

## Which file to download

Every release is published on the
[ZeeOS releases page](https://github.com/zeewolf121-rgb/zeeos/releases). The names follow
the pattern below, where `<ver>` is the release version.

| File | Use it for |
|---|---|
| `zeeos-<ver>-x86_64.iso` | PCs and Intel Macs, and x86_64 virtual machines |
| `zeeos-<ver>-aarch64.iso` | ARM virtual machines, such as UTM on an Apple silicon Mac |
| `zeeos-<ver>-aarch64.utm.zip` | A ready-made UTM virtual machine for an Apple silicon Mac. It contains an installed system, not an installer |
| `SHA256SUMS`, `SHA256SUMS.minisig` | Checksums and their signature |
| `zeeos-ci.pub`, `zeeos-ci.pub.minisig`, `zeeos-root.pub` | Keys used to check the signatures |

Bare-metal Apple silicon Macs are not supported in v1. The aarch64 images are for virtual
machines.

## What is tested, and what is not

This table follows the CI evidence on `main`, not the intended targets. The runs are unattended
QEMU or Mac test runs from the repository's own harness. They are not manual, hands-on tests.

| Target | Covered by CI (run on `main`) | Not yet tested |
|---|---|---|
| x86_64 ISO boot, Secure Boot on and off, QEMU + OVMF | [build-iso run 40317554090](https://github.com/zeewolf121-rgb/zeeos/actions/runs/40317554090) (commit 7a2a293, `boot` cells) | Physical PCs |
| x86_64 unattended install: erase, install alongside, LUKS2, refused BitLocker, refused hibernated NTFS | [install-test run 42421326057](https://github.com/zeewolf121-rgb/zeeos/actions/runs/42421326057) (commit a9984c9) | Interactive install on physical PCs |
| aarch64 ISO boot, Secure Boot on and off, on the maintainer's Mac | build-iso run 40317554090 (`boot` cells) | Interactive install in UTM by an end user |
| aarch64 unattended install: erase, LUKS2 | install-test run 42421326057 | Interactive install in UTM by an end user |
| UTM bundle (`.utm.zip`): disk build, boot with UTM's firmware, `utm-test` | [utm-disk run 42614399714](https://github.com/zeewolf121-rgb/zeeos/actions/runs/42614399714) (commit 32b36fa) | Opening the bundle in UTM.app by an end user |
| USB media (Rufus, Etcher, dd) | Not covered | Everything |
| VirtualBox, VMware, Hyper-V, QEMU user setups | Not covered | Everything |
| Intel Mac, T2 Mac | Not covered | Everything |
| Windows Update and BitLocker after dual boot | Not covered | Everything (Phase 6 manual gate, P6-G) |

Secure Boot in the UTM bundle is not enforced by UTM's firmware, so the bundle's CI boot is not a
Secure Boot test (see `vm/README.md`).

The Phase 6 manual gate (MISSION §14) has not run yet. Until it passes, treat every
physical-hardware and third-party-tool statement in these guides as expected behaviour,
not as verified behaviour.

## Screenshots

These guides contain no screenshots yet. Screenshots will be added only from CI artifacts.

## Maintainers

Owner: `docs-writer` (see `docs/agents.md`). Other agents: open an issue instead of editing here.
